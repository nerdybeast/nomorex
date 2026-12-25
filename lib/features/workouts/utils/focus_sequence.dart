import '../../../core/utils/weight_converter.dart';
import '../../../shared/models/one_rep_max.dart';
import '../../../shared/models/set_type.dart';
import '../models/workout.dart';
import '../models/workout_exercise.dart';
import '../models/workout_set.dart';
import 'set_resolver.dart';

/// One set in the order focus mode walks a workout, with the exercise it
/// belongs to.
class FocusSet {
  const FocusSet({required this.exercise, required this.set});

  final WorkoutExercise exercise;
  final WorkoutSet set;

  /// Logged or skipped: nothing left to do on it.
  bool get isHandled => set.status != SetStatus.pending;

  List<WorkoutSet> get _sameType => [for (final s in exercise.sets) if (s.setType == set.setType) s];

  /// The set's place among the exercise's sets of its type, from 1, as the
  /// workout screen numbers them.
  int get number => _sameType.indexWhere((s) => s.id == set.id) + 1;

  /// "Set 4", "Warm-up 1".
  String get label => '${set.setType.isWorking ? 'Set' : set.setType.label} $number';

  /// "Set 4 of 6", "Warm-up 1 of 2".
  String get heading => '$label of ${_sameType.length}';
}

/// Every set of [workout] in the order it's done. Exercises with no sets
/// have nothing to show, so they're left out.
List<FocusSet> focusSets(Workout workout) => [
      for (final ex in workout.exercises)
        for (final s in ex.sets) FocusSet(exercise: ex, set: s),
    ];

/// The set to go to from [from]: the next one not logged or skipped, else
/// the first one left behind, else null when only [from] (or nothing) is
/// left. Pass -1 for the set to open on.
int? nextPendingIndex(List<FocusSet> sets, int from) {
  for (var i = from + 1; i < sets.length; i++) {
    if (!sets[i].isHandled) return i;
  }
  for (var i = 0; i < from; i++) {
    if (!sets[i].isHandled) return i;
  }
  return null;
}

/// Whether the set at [index] is the exercise's last hard set: not done yet,
/// with no working set still to do after it. A warm-up or cool-down never is,
/// unless the exercise has nothing else.
bool isLastSet(List<FocusSet> sets, int index) {
  final f = sets[index];
  if (f.isHandled) return false;
  final counted = countedSets(f.exercise.sets, (s) => s.setType);
  final at = counted.indexWhere((s) => s.id == f.set.id);
  return at >= 0 && counted.skip(at + 1).every((s) => s.status != SetStatus.pending);
}

/// One exercise's piece of the progress bar.
class FocusSegment {
  const FocusSegment({required this.exerciseId, required this.total, required this.handled});

  /// The workout_exercise's id.
  final String exerciseId;
  final int total;

  /// Sets logged or skipped.
  final int handled;
}

/// The progress bar's pieces, one per exercise with sets, in order.
List<FocusSegment> focusSegments(Workout workout) => [
      for (final ex in workout.exercises)
        if (ex.sets.isNotEmpty)
          FocusSegment(
            exerciseId: ex.id,
            total: ex.sets.length,
            handled: ex.sets.where((s) => s.status != SetStatus.pending).length,
          ),
    ];

/// The weight a set with no prescribed load starts from: the one last logged
/// for the same exercise in this workout, on a set of the same type (a
/// warm-up's weight says nothing about a working set). Null when there's
/// none, and for a set that prescribes a load ([prescribedKg]), takes none,
/// or is already done.
double? lastUsedWeightKg(WorkoutSet set, WorkoutExercise exercise, double? prescribedKg) {
  if (prescribedKg != null || isNoLoad(set.weightMode) || set.isDone) return null;
  WorkoutSet? latest;
  for (final s in exercise.sets) {
    if (s.id == set.id || s.setType != set.setType || !s.isDone || s.actualWeightKg == null) continue;
    final at = s.loggedAt;
    final before = latest?.loggedAt;
    if (latest == null || before == null || (at != null && !at.isBefore(before))) latest = s;
  }
  return latest?.actualWeightKg;
}

/// The lifter's 1RM to show with an exercise, and the lift it's for when
/// that isn't the exercise itself.
class ExerciseOneRepMax {
  const ExerciseOneRepMax({required this.max, this.otherLift});

  final OneRepMax max;

  /// The basis lift's name ("Clean & Jerk"), or null for the exercise's own.
  final String? otherLift;

  String get label => otherLift == null ? 'Your 1RM' : 'Your $otherLift 1RM';
}

/// The 1RM behind [exercise]: the one [set]'s percentage resolves from (its
/// first percentage set when no set is given), else the exercise's own. Null
/// when the lifter has none.
ExerciseOneRepMax? exerciseOneRepMax(
  WorkoutExercise exercise, {
  WorkoutSet? set,
  required Map<String, OneRepMax> byExerciseId,
  required Map<String, OneRepMax> byExerciseName,
}) {
  final source = set ?? exercise.sets.where((s) => s.weightMode == 'percentage').firstOrNull;
  final basis = source?.weightMode == 'percentage' ? source : null;
  final name = basis?.basisExerciseName ?? exercise.exerciseName;
  final id = basis == null ? exercise.exerciseId : resolveBasisExerciseId(basis, exercise);
  final max = lookupOneRepMax(
    basisExerciseId: id,
    basisExerciseName: name,
    byExerciseId: byExerciseId,
    byExerciseName: byExerciseName,
  );
  return max == null ? null : ExerciseOneRepMax(max: max, otherLift: id == exercise.exerciseId ? null : name);
}

/// How the load changes from one set to the next, "+8 lbs", "−2.5 kg" or
/// "Same weight", counted in the numbers on screen (108 → 116 lbs is +8).
/// With both units shown it's in lbs, the one that leads.
String weightStep(double fromKg, double toKg, String preference) {
  final lbs = preference != 'kg';
  double shown(double kg) {
    final v = lbs ? kgToLbs(kg) : kg;
    return preference == 'both' ? v.roundToDouble() : (v * 10).roundToDouble() / 10;
  }

  final delta = shown(toKg) - shown(fromKg);
  if (delta.abs() < 0.05) return 'Same weight';
  final n = delta.abs().toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
  return '${delta > 0 ? '+' : '−'}$n ${lbs ? 'lbs' : 'kg'}';
}
