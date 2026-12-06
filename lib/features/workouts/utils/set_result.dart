import '../../../core/utils/distance_converter.dart';
import '../../../shared/models/one_rep_max.dart';
import '../../../shared/models/set_measure.dart';
import '../../../shared/models/set_type.dart';
import '../models/workout.dart';
import '../models/workout_exercise.dart';
import '../models/workout_set.dart';
import 'set_resolver.dart';
import 'set_target.dart';

/// Within this much of the prescribed load, a logged weight counts as the
/// prescription: entering 139 lbs for a 63 kg set is 63.05 kg, not a change.
const kSameLoadToleranceKg = 0.25;

/// The load a set prescribes, in kg: the fixed load, or the bottom of a %1RM
/// range resolved against [oneRepMax]. Null for an open-load set and for a
/// percentage set with nothing to resolve against.
///
/// A finished percentage set answers with the load stored when it finished
/// (`resolved_weight_kg`), never one re-resolved from today's 1RM.
double? prescribedWeightKg(WorkoutSet set, OneRepMax? oneRepMax) =>
    set.resolvedWeightKg ??
    resolveSetWeightRangeKg(
      weightMode: set.weightMode,
      percentage: set.percentage,
      percentageMax: set.percentageMax,
      absoluteWeightKg: set.absoluteWeightKg,
      oneRepMaxKg: oneRepMax?.kg,
    )?.low;

/// How a set's result came about, for the finish summary and the log chip.
enum SetResultKind {
  /// The lifter skipped it.
  skipped,

  /// The lifter saved it in the Log set sheet.
  logged,

  /// Nobody logged it: it's assumed done as prescribed (and the server
  /// writes exactly that when the workout finishes).
  assumed,
}

/// What a set will be saved as: what the lifter logged, or, for a set they
/// didn't, the prescription (the bottom of a rep range, and the prescribed
/// load). Weights in kg.
class SetResult {
  const SetResult({
    required this.kind,
    required this.reps,
    required this.weightKg,
    required this.rpe,
    required this.prescribedKg,
    required this.prescribedReps,
    this.amount,
  });

  /// A time, distance or calories set's amount, in seconds, meters or
  /// calories: what was logged, else the prescription's bottom (what the
  /// server fills at the finish). Null on a reps set and a skipped one.
  final double? amount;

  final SetResultKind kind;
  final int? reps;
  final double? weightKg;
  final double? rpe;
  final double? prescribedKg;
  final int? prescribedReps;

  bool get isSkipped => kind == SetResultKind.skipped;

  /// The lifter used a different load than prescribed.
  bool get weightChanged =>
      kind == SetResultKind.logged &&
      weightKg != null &&
      prescribedKg != null &&
      (weightKg! - prescribedKg!).abs() > kSameLoadToleranceKg;

  /// The logged reps fall outside what was prescribed (a range counts
  /// anything from its bottom to its top as on target).
  bool repsDiffer(WorkoutSet set) {
    if (kind != SetResultKind.logged || reps == null || set.targetReps == null) return false;
    final top = set.targetRepsMax ?? set.targetReps!;
    return reps! < set.targetReps! || reps! > top;
  }

  /// The logged amount falls outside what was prescribed (a range counts
  /// anything from its bottom to its top as on target).
  bool amountDiffers(WorkoutSet set) {
    if (kind != SetResultKind.logged || set.measure.isReps || amount == null || set.targetAmount == null) return false;
    final top = set.targetAmountMax ?? set.targetAmount!;
    return amount! < set.targetAmount! - 1e-9 || amount! > top + 1e-9;
  }

  /// Weight × reps, in kg; 0 when either is unknown or the set was skipped.
  double get volumeKg => isSkipped || weightKg == null || reps == null ? 0 : weightKg! * reps!;
}

/// The result [set] will be saved with, given the load it prescribes
/// ([prescribedKg], from [prescribedWeightKg]).
SetResult setResultOf(WorkoutSet set, double? prescribedKg) {
  if (set.isSkipped) {
    return SetResult(
      kind: SetResultKind.skipped,
      reps: null,
      weightKg: null,
      rpe: null,
      prescribedKg: prescribedKg,
      prescribedReps: set.targetReps,
    );
  }
  // Done without a log time: assumed when the workout finished.
  final logged = set.isDone && set.loggedAt != null;
  return SetResult(
    kind: logged ? SetResultKind.logged : SetResultKind.assumed,
    reps: set.actualReps ?? set.targetReps,
    amount: set.measure.isReps ? null : (actualOf(set, set.measure) ?? set.targetAmount),
    weightKg: set.actualWeightKg ?? (isOpenLoad(set.weightMode) || isNoLoad(set.weightMode) ? null : prescribedKg),
    rpe: set.actualRpe,
    prescribedKg: prescribedKg,
    prescribedReps: set.targetReps,
  );
}

/// What [set] has recorded in [measure]: logged reps, seconds, meters or
/// calories, or null.
double? actualOf(WorkoutSet set, SetMeasure measure) => actualAmountFor(
      measure,
      actualReps: set.actualReps,
      actualDurationS: set.actualDurationS,
      actualDistanceM: set.actualDistanceM,
      actualCalories: set.actualCalories,
    );

/// What [set] recorded besides its own measure, score first: "1:42", or a
/// time and calories on a distance set. Reps count only on a set that isn't
/// measured in reps.
List<(SetMeasure, double)> recordedExtras(WorkoutSet set) {
  final order = [?set.scoreMeasure, for (final m in SetMeasure.values) if (m != set.scoreMeasure) m];
  return [
    for (final m in order)
      if (m != set.measure)
        if (actualOf(set, m) case final v?) (m, v),
  ];
}

/// A set's score not recorded yet: it names one ("for time") and nothing is
/// logged in it. The server never fills a score, so finishing leaves it
/// empty.
bool scoreMissing(WorkoutSet set) =>
    !set.isSkipped && set.scoreMeasure != null && actualOf(set, set.scoreMeasure!) == null;

/// "500 m · 1:42": [set]'s amount ([amount], when given) and everything
/// else it recorded, each in its own unit.
String measuresLine(WorkoutSet set, DistanceUnit distanceUnit, {double? amount}) => [
      if (amount != null) formatMeasureValue(set.measure, amount, distanceUnit),
      for (final (m, v) in recordedExtras(set)) formatMeasureValue(m, v, distanceUnit),
    ].join(' · ');

/// [prescribedWeightKg] for a set of [exercise], resolving a percentage set
/// against the viewer's 1RM for its basis lift (by id, then by name).
double? prescribedWeightKgIn(
  WorkoutSet set,
  WorkoutExercise exercise, {
  required Map<String, OneRepMax> byExerciseId,
  required Map<String, OneRepMax> byExerciseName,
}) =>
    prescribedWeightKg(
      set,
      lookupOneRepMax(
        basisExerciseId: resolveBasisExerciseId(set, exercise),
        basisExerciseName: set.basisExerciseName ?? exercise.exerciseName,
        byExerciseId: byExerciseId,
        byExerciseName: byExerciseName,
      ),
    );

/// What a percentage set resolved to, for `finish_workout`: the load and
/// the 1RM it came from, so the finished workout keeps both.
class ResolvedLoad {
  const ResolvedLoad({required this.weightKg, required this.oneRepMax});

  final double weightKg;
  final OneRepMax oneRepMax;

  Map<String, Object> toJson(String setId) => {
        'set_id': setId,
        'weight_kg': weightKg,
        'one_rep_max_kg': oneRepMax.kg,
        'one_rep_max_estimated': oneRepMax.isEstimated,
      };
}

/// The loads to hand `finish_workout` for the percentage sets of [exercises]
/// (by set id): what each resolves to now and from which 1RM, so the
/// finished workout keeps them. Sets with no 1RM to resolve against are left
/// out.
Map<String, ResolvedLoad> resolvedPercentageLoads(
  List<WorkoutExercise> exercises, {
  required Map<String, OneRepMax> byExerciseId,
  required Map<String, OneRepMax> byExerciseName,
}) {
  final out = <String, ResolvedLoad>{};
  for (final ex in exercises) {
    for (final s in ex.sets) {
      if (s.weightMode != 'percentage') continue;
      final max = lookupOneRepMax(
        basisExerciseId: resolveBasisExerciseId(s, ex),
        basisExerciseName: s.basisExerciseName ?? ex.exerciseName,
        byExerciseId: byExerciseId,
        byExerciseName: byExerciseName,
      );
      final kg = max == null ? null : prescribedWeightKg(s, max);
      if (max != null && kg != null) out[s.id] = ResolvedLoad(weightKg: kg, oneRepMax: max);
    }
  }
  return out;
}

/// A workout's sets counted the way its screens count them: working sets
/// only, unless an exercise has none (`countedSets`).
class WorkoutTotals {
  const WorkoutTotals({
    required this.total,
    required this.skipped,
    required this.volumeKg,
    this.distanceM = 0,
    this.calories = 0,
    this.distanceUnit,
  });

  final int total;
  final int skipped;
  int get done => total - skipped;

  /// Weight × reps over the sets done, in kg. Sets with no load add
  /// nothing.
  final double volumeKg;

  /// Meters and calories over the sets done: their own measure, a score, or
  /// anything else recorded.
  final double distanceM;
  final double calories;

  /// The unit every set that added distance reads in (its own, else its
  /// exercise's), when they agree (a session of rows reads in meters, a run
  /// written in miles in miles), else null for the lifter's own.
  final DistanceUnit? distanceUnit;
}

/// [WorkoutTotals] for [workout]. Percentage loads resolve against the
/// given 1RMs only where nothing was stored; pass none for a finished
/// workout, whose stored loads must never be re-resolved from today's 1RM.
WorkoutTotals workoutTotals(
  Workout workout, {
  Map<String, OneRepMax> byExerciseId = const {},
  Map<String, OneRepMax> byExerciseName = const {},
}) {
  var total = 0;
  var skipped = 0;
  var volumeKg = 0.0;
  var distanceM = 0.0;
  var calories = 0.0;
  final pinned = <DistanceUnit?>{};
  for (final ex in workout.exercises) {
    for (final s in countedSets(ex.sets, (s) => s.setType)) {
      final r = setResultOf(s, prescribedWeightKgIn(s, ex, byExerciseId: byExerciseId, byExerciseName: byExerciseName));
      total++;
      if (r.isSkipped) {
        skipped++;
        continue;
      }
      volumeKg += r.volumeKg;
      double of(SetMeasure m) => s.measure == m ? (r.amount ?? 0) : (actualOf(s, m) ?? 0);
      final d = of(SetMeasure.distance);
      if (d > 0) {
        distanceM += d;
        // A distance set's own unit ("1 mi"), else the exercise's.
        pinned.add(s.measure == SetMeasure.distance ? s.distanceUnit ?? ex.distanceUnit : ex.distanceUnit);
      }
      calories += of(SetMeasure.calories);
    }
  }
  return WorkoutTotals(
    total: total,
    skipped: skipped,
    volumeKg: volumeKg,
    distanceM: distanceM,
    calories: calories,
    distanceUnit: pinned.length == 1 ? pinned.single : null,
  );
}
