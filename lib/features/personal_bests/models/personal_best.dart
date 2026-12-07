/// What a `personal_bests` entry is (#231). Every entry from before #231 is a
/// [record]. The 1RM percentages resolve from is the latest usable entry
/// whatever its kind; the kind only changes how it's labelled.
enum MaxKind {
  /// A real personal best: the only kind that earns the trophy.
  record('record'),

  /// "What I can lift now", entered from the Maxes view.
  current('current'),

  /// A current max taken from logged sets (#234, #235).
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
  });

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

  /// The logged set a [MaxKind.fromWorkout] entry was taken from, while it
  /// still exists.
  final String? sourceWorkoutSetId;

  factory PersonalBest.fromJson(Map<String, dynamic> json) {
    final exerciseMap = json['exercises'] as Map<String, dynamic>?;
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
    );
  }
}
