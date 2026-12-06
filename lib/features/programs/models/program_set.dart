import '../../../core/utils/distance_converter.dart';
import '../../../shared/models/editable_set_row.dart';
import '../../../shared/models/set_measure.dart';
import '../../../shared/models/set_type.dart';

/// Template equivalent of [WorkoutSet] — same shape minus the logging-only
/// fields (`status`, `actualWeightKg`, `actualReps`), which stay
/// workout-only.
class ProgramSet {
  const ProgramSet({
    required this.id,
    required this.programExerciseId,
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
    this.basisExerciseId,
    this.basisExerciseName,
  });

  final String id;
  final String programExerciseId;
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
  final String? basisExerciseId;
  final String? basisExerciseName;

  factory ProgramSet.fromJson(Map<String, dynamic> json) {
    final basisExerciseMap = json['exercises'] as Map<String, dynamic>?;
    return ProgramSet(
      id: json['id'] as String,
      programExerciseId: json['program_exercise_id'] as String,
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
      basisExerciseId: json['basis_exercise_id'] as String?,
      basisExerciseName: basisExerciseMap?['name'] as String?,
    );
  }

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
