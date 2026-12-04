import 'package:riverpod_annotation/riverpod_annotation.dart';
import '../models/workout.dart';
import 'finished_workouts_provider.dart';

part 'workout_group_history_provider.g.dart';

/// Whether this workout-group has at least one finished completion —
/// derived from [finishedWorkoutsProvider]'s already-loaded list, mirroring
/// [prHistoryProvider]'s pattern. Drives whether a not-started workout's
/// detail screen offers "Do This Workout Again" instead of plain
/// "Start Workout".
@riverpod
bool groupHasFinishedHistory(Ref ref, String groupId) {
  final all = ref.watch(finishedWorkoutsProvider).asData?.value ?? const [];
  return all.any((w) => w.workoutGroupId == groupId);
}

/// The most recent finished session of this workout-group other than
/// [workoutId]: what a repeated workout compares itself with ("+10 kg since
/// Dec 2"). From [finishedWorkoutsProvider], which is newest first.
@riverpod
Workout? lastFinishedSession(Ref ref, String groupId, String workoutId) {
  final all = ref.watch(finishedWorkoutsProvider).asData?.value ?? const [];
  for (final w in all) {
    if (w.workoutGroupId == groupId && w.id != workoutId) return w;
  }
  return null;
}
