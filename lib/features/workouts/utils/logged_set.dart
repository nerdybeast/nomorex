import '../models/set_status.dart';

/// What the log sheet asks for.
enum LogAction {
  /// Save the values and mark the set done.
  save,

  /// Mark the set skipped.
  skip,

  /// Back to not logged (also un-skips): saved as prescribed at the finish.
  clear,
}

/// What the log sheet hands back. Weights in kg; each measure null when it
/// wasn't recorded.
class LoggedSet {
  const LoggedSet({
    required this.reps,
    required this.rpe,
    this.weightKg,
    this.durationS,
    this.distanceM,
    this.calories,
  }) : action = LogAction.save;

  const LoggedSet.skip()
      : action = LogAction.skip,
        reps = null,
        rpe = null,
        weightKg = null,
        durationS = null,
        distanceM = null,
        calories = null;

  const LoggedSet.cleared()
      : action = LogAction.clear,
        reps = null,
        rpe = null,
        weightKg = null,
        durationS = null,
        distanceM = null,
        calories = null;

  final LogAction action;
  final int? reps;
  final double? rpe;
  final double? weightKg;
  final double? durationS;
  final double? distanceM;
  final double? calories;

  /// As `log_finished_workout` takes it. A cleared set is sent as done with no
  /// values, which the server fills from the prescription: it may still hold a
  /// log from a session that was discarded.
  Map<String, Object> toJson(String setId) => {
    'set_id': setId,
    'status': (action == LogAction.skip ? SetStatus.skipped : SetStatus.done).db,
    'reps': ?reps,
    'weight_kg': ?weightKg,
    'rpe': ?rpe,
    'duration_s': ?durationS,
    'distance_m': ?distanceM,
    'calories': ?calories,
  };
}
