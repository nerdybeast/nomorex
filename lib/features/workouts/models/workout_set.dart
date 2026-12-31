import '../../../core/utils/distance_converter.dart';
import '../../../shared/models/editable_set_row.dart';
import '../../../shared/models/set_measure.dart';
import '../../../shared/models/set_type.dart';
import 'set_status.dart';

export 'set_status.dart';

class WorkoutSet {
  const WorkoutSet({
    required this.id,
    required this.workoutExerciseId,
    required this.position,
    required this.weightMode,
    this.setType = SetType.working,
    this.measure = SetMeasure.reps,
    this.targetAmount,
    this.targetAmountMax,
    this.scoreMeasure,
    this.distanceUnit,
    this.targetReps,
    this.targetRepsMax,
    this.percentage,
    this.percentageMax,
    this.rpeMin,
    this.rpeMax,
    this.absoluteWeightKg,
    this.note,
    this.status = SetStatus.pending,
    this.loggedAt,
    this.actualWeightKg,
    this.resolvedWeightKg,
    this.basisOneRepMaxKg,
    this.basisOneRepMaxEstimated,
    this.actualReps,
    this.actualRpe,
    this.actualDurationS,
    this.actualDistanceM,
    this.actualCalories,
    this.basisExerciseId,
    this.basisExerciseName,
  });

  final String id;
  final String workoutExerciseId;
  final int position;
  final String weightMode; // 'percentage' | 'absolute' | 'open' (lifter picks) | 'none' (no load)
  /// Warm-up, working or cool-down; a working set unless marked otherwise.
  final SetType setType;
  /// What the set is measured in; reps unless it says otherwise.
  final SetMeasure measure;

  /// A time, distance or calories set's target, in seconds, meters or
  /// calories; null on a reps set, whose target is [targetReps].
  final double? targetAmount;

  /// Top of an amount range; null means a single amount ([targetAmount]).
  final double? targetAmountMax;

  /// The second metric the lifter records as the outcome ("500 m for
  /// time"); null when the set asks for none.
  final SetMeasure? scoreMeasure;

  /// The system a distance set was written in ("1 mi": imperial), so it
  /// reads as written; null follows the exercise, then the lifter
  /// ([distanceUnitFor]).
  final DistanceUnit? distanceUnit;
  final int? targetReps;
  /// Top of a rep range; null means a single rep count ([targetReps]).
  final int? targetRepsMax;
  final double? percentage;
  /// Top of a %1RM range; null means a single percentage.
  final double? percentageMax;
  /// Target effort (1–10); null means none prescribed.
  final double? rpeMin;
  /// Top of an RPE range; null means a single RPE ([rpeMin]).
  final double? rpeMax;
  final double? absoluteWeightKg;
  final String? note;
  /// Pending until the lifter logs or skips it, or the workout finishes
  /// (which marks every set not skipped done, as prescribed).
  final SetStatus status;

  /// When the lifter saved this set themselves; null for a set that was
  /// assumed done as prescribed when the workout finished.
  final DateTime? loggedAt;

  bool get isDone => status == SetStatus.done;
  bool get isSkipped => status == SetStatus.skipped;
  final double? actualWeightKg;

  /// A percentage set's prescribed load as resolved when the workout
  /// finished, so history can compare what was lifted with what was
  /// prescribed after the 1RM has changed. Null on a live workout, and on
  /// fixed-load and open sets.
  final double? resolvedWeightKg;

  /// The 1RM [resolvedWeightKg] came from, and whether it was estimated:
  /// what the lifter's 1RM for the basis lift was the day this workout
  /// finished. Null on a live workout and on non-percentage sets.
  final double? basisOneRepMaxKg;
  final bool? basisOneRepMaxEstimated;
  final int? actualReps;
  /// The effort the lifter logged for this set; null until they log one.
  final double? actualRpe;

  /// What the lifter recorded in seconds, meters and calories: the set's own
  /// measure, its score, or both. Null until recorded (or filled from the
  /// prescription when the workout finishes; a score never is).
  final double? actualDurationS;
  final double? actualDistanceM;
  final double? actualCalories;
  final String? basisExerciseId;
  final String? basisExerciseName;

  factory WorkoutSet.fromJson(Map<String, dynamic> json) {
    final basisExerciseMap = json['exercises'] as Map<String, dynamic>?;
    return WorkoutSet(
      id: json['id'] as String,
      workoutExerciseId: json['workout_exercise_id'] as String,
      position: json['position'] as int,
      weightMode: json['weight_mode'] as String,
      setType: SetType.fromDb(json['set_type']),
      measure: SetMeasure.fromDb(json['measure']),
      targetAmount: (json['target_amount'] as num?)?.toDouble(),
      targetAmountMax: (json['target_amount_max'] as num?)?.toDouble(),
      scoreMeasure: SetMeasure.tryFromDb(json['score_measure']),
      distanceUnit: DistanceUnit.tryFromDb(json['distance_unit']),
      targetReps: json['target_reps'] as int?,
      targetRepsMax: json['target_reps_max'] as int?,
      percentage: (json['percentage'] as num?)?.toDouble(),
      percentageMax: (json['percentage_max'] as num?)?.toDouble(),
      rpeMin: (json['rpe_min'] as num?)?.toDouble(),
      rpeMax: (json['rpe_max'] as num?)?.toDouble(),
      absoluteWeightKg: (json['absolute_weight_kg'] as num?)?.toDouble(),
      note: json['note'] as String?,
      status: SetStatus.fromDb(json['status']),
      loggedAt: DateTime.tryParse(json['logged_at'] as String? ?? ''),
      actualWeightKg: (json['actual_weight_kg'] as num?)?.toDouble(),
      resolvedWeightKg: (json['resolved_weight_kg'] as num?)?.toDouble(),
      basisOneRepMaxKg: (json['basis_one_rep_max_kg'] as num?)?.toDouble(),
      basisOneRepMaxEstimated: json['basis_one_rep_max_estimated'] as bool?,
      actualReps: json['actual_reps'] as int?,
      actualRpe: (json['actual_rpe'] as num?)?.toDouble(),
      actualDurationS: (json['actual_duration_s'] as num?)?.toDouble(),
      actualDistanceM: (json['actual_distance_m'] as num?)?.toDouble(),
      actualCalories: (json['actual_calories'] as num?)?.toDouble(),
      basisExerciseId: json['basis_exercise_id'] as String?,
      basisExerciseName: basisExerciseMap?['name'] as String?,
    );
  }

  /// This set done as prescribed and logged at [loggedAt], with [weightKg] (what
  /// its load comes to) and [rpe]. A rep or amount range counts its bottom.
  WorkoutSet withLog({required DateTime loggedAt, double? weightKg, double? rpe}) => withResult(
        status: SetStatus.done,
        loggedAt: loggedAt,
        weightKg: weightKg,
        reps: measure.isReps ? targetReps : null,
        rpe: rpe,
        durationS: measure == SetMeasure.time ? targetAmount : null,
        distanceM: measure == SetMeasure.distance ? targetAmount : null,
        calories: measure == SetMeasure.calories ? targetAmount : null,
      );

  /// This set's prescription with a result in place of any it had.
  WorkoutSet withResult({
    required SetStatus status,
    DateTime? loggedAt,
    double? weightKg,
    int? reps,
    double? rpe,
    double? durationS,
    double? distanceM,
    double? calories,
  }) => WorkoutSet(
        id: id,
        workoutExerciseId: workoutExerciseId,
        position: position,
        weightMode: weightMode,
        setType: setType,
        measure: measure,
        targetAmount: targetAmount,
        targetAmountMax: targetAmountMax,
        scoreMeasure: scoreMeasure,
        distanceUnit: distanceUnit,
        targetReps: targetReps,
        targetRepsMax: targetRepsMax,
        percentage: percentage,
        percentageMax: percentageMax,
        rpeMin: rpeMin,
        rpeMax: rpeMax,
        absoluteWeightKg: absoluteWeightKg,
        note: note,
        status: status,
        loggedAt: loggedAt,
        actualWeightKg: weightKg,
        actualReps: reps,
        actualRpe: rpe,
        actualDurationS: durationS,
        actualDistanceM: distanceM,
        actualCalories: calories,
        basisExerciseId: basisExerciseId,
        basisExerciseName: basisExerciseName,
      );

  EditableSetRow toEditableRow() => EditableSetRow(
        id: id,
        targetReps: targetReps,
        targetRepsMax: targetRepsMax,
        weightMode: weightMode,
        setType: setType,
        measure: measure,
        targetAmount: targetAmount,
        targetAmountMax: targetAmountMax,
        scoreMeasure: scoreMeasure,
        distanceUnit: distanceUnit,
        percentage: percentage,
        percentageMax: percentageMax,
        rpeMin: rpeMin,
        rpeMax: rpeMax,
        absoluteWeightKg: absoluteWeightKg,
        basisExerciseId: basisExerciseId,
        basisExerciseName: basisExerciseName,
        note: note,
      );
}
