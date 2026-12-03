/// Where a set of a workout stands (`workout_sets.status`): nothing recorded
/// yet, done, or skipped. Finishing a workout marks every set that isn't
/// skipped done, so "pending" only exists before then.
enum SetStatus {
  pending('pending'),
  done('done'),
  skipped('skipped');

  const SetStatus(this.db);

  final String db;

  /// Reads an unknown value as pending, so a status added on the server
  /// later doesn't break an older app.
  static SetStatus fromDb(Object? value) =>
      values.firstWhere((s) => s.db == value, orElse: () => SetStatus.pending);
}
