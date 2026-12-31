import '../../../core/utils/distance_converter.dart';
import '../../../shared/models/set_measure.dart';
import '../../../shared/models/set_type.dart';

/// What each set of a batch asks for besides its load: reps (the batch's own
/// reps fields), or a time, distance or calories amount (seconds, meters or
/// calories), and optionally a score the lifter records ("for time").
class SetMeasureTarget {
  const SetMeasureTarget({this.measure = SetMeasure.reps, this.amount, this.amountMax, this.score, this.distanceUnit});

  final SetMeasure measure;

  /// Null on a reps set; required otherwise.
  final double? amount;

  /// Top of an amount range; null means a single amount.
  final double? amountMax;

  /// Never the set's own [measure].
  final SetMeasure? score;

  /// The system a distance was entered in, saved so the set reads as written;
  /// ignored unless [measure] is distance.
  final DistanceUnit? distanceUnit;

  static const reps = SetMeasureTarget();
}

/// The target columns of one set: `target_reps`/`target_reps_max` for a reps
/// set, `target_amount`/`target_amount_max` otherwise (the database refuses
/// both at once), plus `measure`, `score_measure` and a distance's `distance_unit`. Every key is present,
/// so a group rewrite clears what the old prescription had.
Map<String, Object?> targetColumns(SetMeasureTarget target, int reps, int? repsMax) {
  final isReps = target.measure.isReps;
  return {
    'measure': target.measure.dbValue,
    'target_reps': isReps ? reps : null,
    'target_reps_max': isReps ? repsMax : null,
    'target_amount': isReps ? null : target.amount,
    'target_amount_max': isReps ? null : target.amountMax,
    'score_measure': target.score == target.measure ? null : target.score?.dbValue,
    'distance_unit': target.measure == SetMeasure.distance ? target.distanceUnit?.dbValue : null,
  };
}

/// One percentage-mode set staged for insert by the "Add sets" sheet's %1RM
/// load, before `WorkoutDetailNotifier.addPercentageSets` writes it.
/// Every optional field is null for "not prescribed" / "a single value".
class ParsedSet {
  const ParsedSet(
    this.targetReps,
    this.percentage, {
    this.basisExerciseId,
    this.targetRepsMax,
    this.percentageMax,
    this.rpeMin,
    this.rpeMax,
    this.setType = SetType.working,
    this.target = SetMeasureTarget.reps,
    this.lastSetRpe,
  });
  /// Ignored unless [target] is reps.
  final int targetReps;
  /// Top of a rep range; null means a single rep count ([targetReps]).
  final int? targetRepsMax;
  final SetMeasureTarget target;
  final double percentage;
  /// Top of a %1RM range; null means a single percentage.
  final double? percentageMax;
  final String? basisExerciseId;
  /// Target effort; null means none prescribed.
  final double? rpeMin;
  /// Top of an RPE range; null means a single RPE ([rpeMin]).
  final double? rpeMax;
  final SetType setType;

  /// Logging a finished workout only: how hard the batch's last set was. A
  /// result rather than a prescription, so it's never in [prescription].
  final double? lastSetRpe;

  /// This set's prescription columns, as `replace_*_set_group` and an insert
  /// take them.
  Map<String, Object?> prescription({String? note}) => {
        ...targetColumns(target, targetReps, targetRepsMax),
        'weight_mode': 'percentage',
        'percentage': percentage,
        'percentage_max': percentageMax,
        'absolute_weight_kg': null,
        'basis_exercise_id': basisExerciseId,
        'rpe_min': rpeMin,
        'rpe_max': rpeMax,
        'set_type': setType.dbValue,
        'note': note,
      };
}

/// One "Add sets" batch with a fixed, open or no load, before
/// `addAbsoluteSets` writes it as [sets] identical rows. [weightKg] is
/// already converted from the sheet's display unit, and is null for an
/// open-load batch (`weight_mode = 'open'`: no prescribed load, the lifter
/// picks it) and a [noLoad] one (`'none'`: no load at all, an Assault Bike or
/// a plank).
class AbsoluteSetBatch {
  const AbsoluteSetBatch({
    required this.sets,
    required this.reps,
    this.repsMax,
    required this.weightKg,
    this.rpeMin,
    this.rpeMax,
    this.setType = SetType.working,
    this.target = SetMeasureTarget.reps,
    this.noLoad = false,
    this.lastSetRpe,
  });
  final int sets;
  /// Ignored unless [target] is reps.
  final int reps;
  final int? repsMax;
  final double? weightKg;
  final double? rpeMin;
  final double? rpeMax;
  final SetType setType;
  final SetMeasureTarget target;
  final bool noLoad;

  /// As [ParsedSet.lastSetRpe].
  final double? lastSetRpe;

  String get weightMode => noLoad ? 'none' : (weightKg == null ? 'open' : 'absolute');

  /// One set's prescription columns, as `replace_*_set_group` and an insert
  /// take them.
  Map<String, Object?> prescription({String? note}) => {
        ...targetColumns(target, reps, repsMax),
        'weight_mode': weightMode,
        'absolute_weight_kg': noLoad ? null : weightKg,
        'percentage': null,
        'percentage_max': null,
        'basis_exercise_id': null,
        'rpe_min': rpeMin,
        'rpe_max': rpeMax,
        'set_type': setType.dbValue,
        'note': note,
      };
}
