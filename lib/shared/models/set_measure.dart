/// What a set is measured in. Stored as `measure` on `workout_sets` and
/// `program_sets` (text, checked `in ('reps', 'time', 'distance',
/// 'calories')`, default `'reps'`; `20261205200637_set_measures.sql`).
///
/// A reps set keeps its target in `target_reps` / `target_reps_max`. The other
/// measures keep theirs in `target_amount` / `target_amount_max`, stored in
/// seconds, meters or calories; only the screen converts.
///
/// The same values name a set's `score_measure`: the second metric the lifter
/// records as the outcome ("500 m for time"), never the set's own measure.
enum SetMeasure {
  reps('reps', 'Reps', 'for reps'),
  time('time', 'Time', 'for time'),
  distance('distance', 'Distance', 'for distance'),
  calories('calories', 'Calories', 'for calories');

  const SetMeasure(this.dbValue, this.label, this.scoreLabel);

  /// The value stored in the `measure` / `score_measure` column.
  final String dbValue;

  /// How the measure is named in a picker ("Distance").
  final String label;

  /// How the measure reads as a set's score ("for time").
  final String scoreLabel;

  /// The measure stored as [value]. Anything unknown, including a measure
  /// added on the server after this app version shipped, reads as [reps],
  /// so an older app shows the set rather than failing.
  static SetMeasure fromDb(Object? value) => tryFromDb(value) ?? reps;

  /// [fromDb] for a nullable column (`score_measure`): null, or a value this
  /// app doesn't know, reads as no score.
  static SetMeasure? tryFromDb(Object? value) {
    for (final m in values) {
      if (m.dbValue == value) return m;
    }
    return null;
  }

  bool get isReps => this == reps;
}
