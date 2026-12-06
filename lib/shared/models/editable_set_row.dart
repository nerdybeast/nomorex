import '../../core/utils/distance_converter.dart';
import 'set_measure.dart';
import 'set_type.dart';

/// Presentation-only view of a set for authoring UIs (add/remove sets,
/// pick a percentage basis). Both `WorkoutSet` and `ProgramSet` map to this
/// so `SetEditor` can be shared between editing a logged workout and
/// authoring a program — deliberately excludes logging-only fields
/// (`status`, `actualWeightKg`, `actualReps`), which stay workout-only.
class EditableSetRow {
  const EditableSetRow({
    required this.id,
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
    this.basisExerciseId,
    this.basisExerciseName,
    this.note,
  });

  final String id;
  final int? targetReps;
  /// Top of a rep range; null means a single rep count ([targetReps]).
  final int? targetRepsMax;
  final String weightMode; // 'percentage' | 'absolute' | 'open' (lifter picks) | 'none' (no load)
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
  final double? percentage;
  /// Top of a %1RM range; null means a single percentage.
  final double? percentageMax;
  /// Target effort (1–10); null means none prescribed.
  final double? rpeMin;
  /// Top of an RPE range; null means a single RPE ([rpeMin]).
  final double? rpeMax;
  final double? absoluteWeightKg;
  final String? basisExerciseId;
  final String? basisExerciseName;

  /// A per-set note. Part of what makes two sets identical: the editor
  /// rewrites a group as copies of its first set, so a differing note would
  /// be overwritten.
  final String? note;
}
