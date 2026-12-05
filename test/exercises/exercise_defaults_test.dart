import 'package:flutter_test/flutter_test.dart';
import 'package:nomorex/core/utils/distance_converter.dart';
import 'package:nomorex/features/exercises/models/exercise.dart';
import 'package:nomorex/features/exercises/models/exercise_defaults.dart';
import 'package:nomorex/shared/models/set_measure.dart';

void main() {
  test('reads the exercise columns, and an unknown load as none set', () {
    final d = ExerciseDefaults.fromJson({
      'default_measure': 'distance',
      'default_score_measure': 'time',
      'default_load': 'heavy',
      'distance_unit': 'metric',
    });
    expect(d, const ExerciseDefaults(measure: SetMeasure.distance, score: SetMeasure.time, distanceUnit: DistanceUnit.metric));
    expect(ExerciseDefaults.fromJson(const {}).isNone, isTrue);
  });

  test('writes columns and admin parameters with nulls for what is unset', () {
    const d = ExerciseDefaults(measure: SetMeasure.calories, load: 'none');
    expect(d.toColumns(), {
      'default_measure': 'calories',
      'default_score_measure': null,
      'default_load': 'none',
      'distance_unit': null,
    });
    expect(d.toAdminParams().keys, ['p_default_measure', 'p_default_score_measure', 'p_default_load', 'p_distance_unit']);
  });

  test("valid drops a score that is the set's own measure, reps included", () {
    expect(const ExerciseDefaults(measure: SetMeasure.time, score: SetMeasure.time).valid.score, isNull);
    expect(const ExerciseDefaults(score: SetMeasure.reps).valid.score, isNull);
    expect(const ExerciseDefaults(measure: SetMeasure.distance, score: SetMeasure.time).valid.score, SetMeasure.time);
  });

  test('summary reads what the sheet starts on', () {
    expect(ExerciseDefaults.none.summary, isNull);
    expect(const ExerciseDefaults(measure: SetMeasure.calories, load: 'none').summary, 'Calories · no load');
    expect(
      const ExerciseDefaults(measure: SetMeasure.distance, score: SetMeasure.time, load: 'none', distanceUnit: DistanceUnit.metric)
          .summary,
      'Distance for time · no load · always metric',
    );
    expect(const ExerciseDefaults(measure: SetMeasure.distance, load: 'weighted').summary, 'Distance');
  });

  test("an exercise's defaults gather its four columns", () {
    const e = Exercise(id: 'x', name: 'Row Erg', isPredefined: true, defaultMeasure: SetMeasure.distance,
        defaultScoreMeasure: SetMeasure.time, defaultLoad: 'none', distanceUnit: DistanceUnit.metric);
    expect(e.defaults, const ExerciseDefaults(measure: SetMeasure.distance, score: SetMeasure.time, load: 'none',
        distanceUnit: DistanceUnit.metric));
  });
}
