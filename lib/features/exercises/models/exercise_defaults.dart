import '../../../core/utils/distance_converter.dart';
import '../../../shared/models/set_measure.dart';

/// What a new batch of an exercise's sets starts on in the Add sets sheet,
/// and the distance unit it always reads in: the `exercises` columns
/// `default_measure`, `default_score_measure`, `default_load` and
/// `distance_unit`. Every field null is "no defaults": reps × weight, in the
/// lifter's own distance unit.
class ExerciseDefaults {
  const ExerciseDefaults({this.measure, this.score, this.load, this.distanceUnit});

  static const none = ExerciseDefaults();

  /// Null means reps.
  final SetMeasure? measure;

  /// A second measure to record ("for time"); never the same as [measure].
  final SetMeasure? score;

  /// [kExerciseLoads]: `'weighted'`, `'bodyweight'` or `'none'`; null means
  /// weighted.
  final String? load;

  /// Null follows the lifter's preference.
  final DistanceUnit? distanceUnit;

  /// The measure a set starts on.
  SetMeasure get effectiveMeasure => measure ?? SetMeasure.reps;

  bool get isNone => measure == null && score == null && load == null && distanceUnit == null;

  /// [score] dropped when it's the same as the measure, which the database
  /// refuses.
  ExerciseDefaults get valid => score == effectiveMeasure ? copyWith(score: null) : this;

  ExerciseDefaults copyWith({
    Object? measure = _keep,
    Object? score = _keep,
    Object? load = _keep,
    Object? distanceUnit = _keep,
  }) =>
      ExerciseDefaults(
        measure: identical(measure, _keep) ? this.measure : measure as SetMeasure?,
        score: identical(score, _keep) ? this.score : score as SetMeasure?,
        load: identical(load, _keep) ? this.load : load as String?,
        distanceUnit: identical(distanceUnit, _keep) ? this.distanceUnit : distanceUnit as DistanceUnit?,
      );

  /// The columns, keyed as the `exercises` table names them.
  Map<String, Object?> toColumns() => {
        'default_measure': measure?.dbValue,
        'default_score_measure': score?.dbValue,
        'default_load': load,
        'distance_unit': distanceUnit?.dbValue,
      };

  /// The admin functions' parameters (`admin_create_exercise`,
  /// `admin_update_exercise`).
  Map<String, Object?> toAdminParams() => {
        'p_default_measure': measure?.dbValue,
        'p_default_score_measure': score?.dbValue,
        'p_default_load': load,
        'p_distance_unit': distanceUnit?.dbValue,
      };

  factory ExerciseDefaults.fromJson(Map<String, dynamic> json) => ExerciseDefaults(
        measure: SetMeasure.tryFromDb(json['default_measure']),
        score: SetMeasure.tryFromDb(json['default_score_measure']),
        load: kExerciseLoads.contains(json['default_load']) ? json['default_load'] as String : null,
        distanceUnit: DistanceUnit.tryFromDb(json['distance_unit']),
      );

  /// "Calories · no load", "Distance for time · meters": what the sheet starts
  /// on, for the admin list. Null when there are no defaults.
  String? get summary {
    if (isNone) return null;
    return [
      [effectiveMeasure.label, if (score != null) score!.scoreLabel].join(' '),
      if (load == 'none') 'no load' else if (load == 'bodyweight') 'bodyweight',
      if (distanceUnit != null) distanceUnit == DistanceUnit.metric ? 'always metric' : 'always imperial',
    ].join(' · ');
  }

  @override
  bool operator ==(Object other) =>
      other is ExerciseDefaults &&
      other.measure == measure &&
      other.score == score &&
      other.load == load &&
      other.distanceUnit == distanceUnit;

  @override
  int get hashCode => Object.hash(measure, score, load, distanceUnit);
}

const _keep = Object();

/// The `default_load` values, in the order the form offers them.
const kExerciseLoads = ['weighted', 'bodyweight', 'none'];
