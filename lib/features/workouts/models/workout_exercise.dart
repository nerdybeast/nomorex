import '../../../core/utils/distance_converter.dart';
import 'workout_set.dart';

class WorkoutExercise {
  const WorkoutExercise({
    required this.id,
    required this.workoutId,
    required this.exerciseId,
    required this.exerciseName,
    required this.position,
    this.notes,
    this.distanceUnit,
    this.sets = const [],
  });

  final String id;
  final String workoutId;
  final String exerciseId;
  final String exerciseName;

  /// The distance unit the catalog pins for this exercise (ergs read in
  /// meters everywhere), or null to follow the lifter's
  /// ([distanceUnitFor]).
  final DistanceUnit? distanceUnit;
  final int position;
  final String? notes;
  final List<WorkoutSet> sets;

  WorkoutExercise withSets(List<WorkoutSet> sets) => WorkoutExercise(
        id: id,
        workoutId: workoutId,
        exerciseId: exerciseId,
        exerciseName: exerciseName,
        distanceUnit: distanceUnit,
        position: position,
        notes: notes,
        sets: sets,
      );

  factory WorkoutExercise.fromJson(Map<String, dynamic> json) {
    final exerciseMap = json['exercises'] as Map<String, dynamic>?;
    final rawSets = (json['workout_sets'] as List?) ?? const [];
    final sets = rawSets
        .map((e) => WorkoutSet.fromJson(e as Map<String, dynamic>))
        .toList()
      ..sort((a, b) => a.position.compareTo(b.position));
    return WorkoutExercise(
      id: json['id'] as String,
      workoutId: json['workout_id'] as String,
      exerciseId: json['exercise_id'] as String,
      exerciseName: exerciseMap?['name'] as String? ?? '',
      distanceUnit: DistanceUnit.tryFromDb(exerciseMap?['distance_unit']),
      position: json['position'] as int,
      notes: json['notes'] as String?,
      sets: sets,
    );
  }
}
