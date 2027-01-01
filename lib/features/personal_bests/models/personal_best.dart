/// How a `personal_bests` entry was made (#231). Every entry from before #231
/// is a [record]. The kind doesn't decide what's an all-time PR: `prRecords()`
/// works that out from every weight the lifter says they lifted ([record] and
/// [current]), and never from an estimate ([fromWorkout]).
enum MaxKind {
  /// Entered as a PR (Add PR), or a set logged in a workout: a PR, or one
  /// the lifter took as their current max.
  record('record'),

  /// A current max the lifter typed: a weight they've lifted, so it can turn
  /// out to be a PR as well.
  current('current'),

  /// A current max worked out from logged sets (#234, #235): an estimate, so
  /// never a PR.
  fromWorkout('from_workout');

  const MaxKind(this.dbValue);

  final String dbValue;

  /// Unknown values read as [record], so a kind added on the server later
  /// doesn't break an older app.
  static MaxKind fromDb(String? value) =>
      MaxKind.values.firstWhere((k) => k.dbValue == value, orElse: () => MaxKind.record);
}

class PersonalBest {
  const PersonalBest({
    required this.id,
    required this.userId,
    required this.exerciseId,
    required this.exerciseName,
    required this.weightKg,
    required this.reps,
    required this.date,
    this.notes,
    required this.updatedAt,
    this.kind = MaxKind.record,
    this.sourceWorkoutSetId,
    this.sourceWorkoutTitle,
    this.sourceProgramInstanceId,
    this.setsCurrentMax = true,
    this.currentMaxOn,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? updatedAt;

  final String id;
  final String userId;
  final String exerciseId;
  final String exerciseName;
  final double weightKg;
  final int reps;
  final DateTime date;
  final String? notes;
  final DateTime updatedAt;
  final MaxKind kind;

  /// When it was saved. Unlike [updatedAt] it never moves, so it breaks ties
  /// between entries on one day.
  final DateTime createdAt;

  /// The logged set it was taken from (a PR or a [MaxKind.fromWorkout]
  /// entry), while it still exists, and the title of that set's workout.
  final String? sourceWorkoutSetId;
  final String? sourceWorkoutTitle;

  /// The program run that set's workout belongs to, if any.
  final String? sourceProgramInstanceId;

  /// Whether it takes part in working out the current max (#249). A PR the
  /// lifter kept their current max over doesn't.
  final bool setsCurrentMax;

  /// The day it became the current max, when that isn't [date]: an old PR
  /// entered today and used as the current max.
  final DateTime? currentMaxOn;

  /// The date it counts as the current max from.
  DateTime get currentMaxDate => currentMaxOn ?? date;

  /// Whether the weight was actually lifted, rather than estimated.
  bool get isLifted => kind != MaxKind.fromWorkout;

  factory PersonalBest.fromJson(Map<String, dynamic> json) {
    final exerciseMap = json['exercises'] as Map<String, dynamic>?;
    final set = json['workout_sets'] as Map<String, dynamic>?;
    final workoutExercise = set?['workout_exercises'] as Map<String, dynamic>?;
    final workout = workoutExercise?['workouts'] as Map<String, dynamic>?;
    DateTime? date(String key) => json[key] == null ? null : DateTime.parse(json[key] as String);
    return PersonalBest(
      id: json['id'] as String,
      userId: json['user_id'] as String,
      exerciseId: json['exercise_id'] as String,
      exerciseName: exerciseMap?['name'] as String? ?? '',
      weightKg: (json['weight_kg'] as num).toDouble(),
      reps: json['reps'] as int,
      date: DateTime.parse(json['date'] as String),
      notes: json['notes'] as String?,
      updatedAt: DateTime.parse(json['updated_at'] as String),
      kind: MaxKind.fromDb(json['kind'] as String?),
      sourceWorkoutSetId: json['source_workout_set_id'] as String?,
      sourceWorkoutTitle: workout?['title'] as String?,
      sourceProgramInstanceId: workout?['program_instance_id'] as String?,
      setsCurrentMax: json['sets_current_max'] as bool? ?? true,
      currentMaxOn: date('current_max_on'),
      createdAt: date('created_at'),
    );
  }
}
