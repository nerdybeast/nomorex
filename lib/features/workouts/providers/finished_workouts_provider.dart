import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/utils/exercise_name.dart';
import '../../auth/providers/auth_provider.dart';
import '../../community/models/community_page.dart';
import '../../personal_bests/utils/finish_milestones.dart';
import '../../personal_bests/utils/max_evidence.dart';
import '../models/workout.dart';
import '../utils/logged_time.dart';
import '../utils/session_maxes.dart';
import 'workout_detail_provider.dart';

part 'finished_workouts_provider.g.dart';

// Finished workouts pile up for as long as someone trains, so nothing here
// loads them all: each provider asks for the part one screen shows. A new
// reader of history gets its own bounded query, never an unfiltered one.
// None of them filters on `is_archived`: archiving a workout keeps its
// sessions in history.

/// What [Workout.fromJson] needs of a workout's own row, for queries that
/// read only part of it.
const _kWorkoutColumns = 'id, user_id, title, date, updated_at, workout_group_id, status, '
    'started_at, finished_at, total_paused_seconds';

/// How many finished workouts Home shows.
const kRecentWorkouts = 5;

/// The latest finished workouts, for Home: no exercises, just what each was
/// and which program it came from.
@Riverpod(keepAlive: true)
class RecentWorkoutsNotifier extends _$RecentWorkoutsNotifier {
  @override
  Future<List<Workout>> build() async {
    ref.watch(authStateProvider);
    final db = Supabase.instance.client;
    final userId = db.auth.currentUser?.id;
    if (userId == null) return [];

    final data = await db
        .from('workouts')
        .select('$_kWorkoutColumns, program_instances(programs(name))')
        .eq('user_id', userId)
        .eq('status', 'finished')
        .order('finished_at', ascending: false)
        .limit(kRecentWorkouts);
    return [for (final row in data) Workout.fromJson(row)];
  }

  Future<void> refresh() async {
    ref.invalidateSelf();
    await future;
  }
}

/// Workout history, newest first, a page at a time: every finished workout,
/// or one workout's sessions with [groupId]. With sets, so each tile can show
/// its session's totals and maxes.
@riverpod
class WorkoutHistoryNotifier extends _$WorkoutHistoryNotifier {
  static const pageSize = 20;

  bool _loadingMore = false;

  @override
  Future<CommunityPage<Workout>> build(String? groupId) async {
    ref.watch(authStateProvider);
    final page = await _fetch(0);
    return CommunityPage(page, hasMore: page.length == pageSize);
  }

  /// Appends the next page. A no-op while one is already loading or when the
  /// last page came back short.
  Future<void> loadMore() async {
    final current = state.asData?.value;
    if (current == null || !current.hasMore || _loadingMore) return;
    _loadingMore = true;
    try {
      final page = await _fetch(current.items.length);
      if (!ref.mounted) return;
      state = AsyncData(CommunityPage([...current.items, ...page], hasMore: page.length == pageSize));
    } finally {
      _loadingMore = false;
    }
  }

  Future<List<Workout>> _fetch(int offset) async {
    final db = Supabase.instance.client;
    final userId = db.auth.currentUser?.id;
    if (userId == null) return [];
    var query = db
        .from('workouts')
        .select('*, workout_exercises(*, exercises(name, distance_unit), workout_sets(*, exercises(name)))')
        .eq('user_id', userId)
        .eq('status', 'finished');
    if (groupId case final id?) query = query.eq('workout_group_id', id);
    final data = await query
        .order('finished_at', ascending: false)
        // A tiebreaker, so workouts finished together can't shift between pages.
        .order('id')
        .range(offset, offset + pageSize - 1);
    return [for (final row in data) Workout.fromJson(row)];
  }
}

/// The finished workouts that can say something about a current max: the last
/// [kMaxEvidenceWindow], newest first, with only their done sets and only the
/// columns the max suggestions and a run's max prompt read. Not for showing a
/// workout: skipped sets and prescriptions are missing.
@Riverpod(keepAlive: true)
class MaxEvidenceWorkoutsNotifier extends _$MaxEvidenceWorkoutsNotifier {
  @override
  Future<List<Workout>> build() async {
    ref.watch(authStateProvider);
    final db = Supabase.instance.client;
    final userId = db.auth.currentUser?.id;
    if (userId == null) return [];

    final data = await db
        .from('workouts')
        .select('$_kWorkoutColumns, program_instance_id, program_instances(programs(name)), '
            'workout_exercises(id, workout_id, exercise_id, position, exercises(name), '
            'workout_sets(id, workout_exercise_id, position, weight_mode, measure, status, logged_at, '
            'target_reps, rpe_min, rpe_max, actual_reps, actual_rpe, actual_weight_kg))')
        .eq('user_id', userId)
        .eq('status', 'finished')
        .gte('finished_at', DateTime.now().subtract(kMaxEvidenceWindow).toUtc().toIso8601String())
        .eq('workout_exercises.workout_sets.status', 'done')
        .order('finished_at', ascending: false);
    return [for (final row in data) Workout.fromJson(row)];
  }
}

/// The latest finished session of a workout's group other than [workoutId]:
/// whether it's been done before, and what a repeat compares itself with
/// ("+10 kg since Dec 2"). Null when there's none.
@riverpod
Future<Workout?> lastFinishedSession(Ref ref, String groupId, String workoutId) async {
  ref.watch(authStateProvider);
  final db = Supabase.instance.client;
  final userId = db.auth.currentUser?.id;
  if (userId == null) return null;

  final data = await db
      .from('workouts')
      .select('*, workout_exercises(*, exercises(name, distance_unit), workout_sets(*, exercises(name)))')
      .eq('user_id', userId)
      .eq('workout_group_id', groupId)
      .eq('status', 'finished')
      .neq('id', workoutId)
      .order('finished_at', ascending: false)
      .limit(1);
  return data.isEmpty ? null : Workout.fromJson(data.first);
}

/// How long the lifter usually trains ([usualWorkoutLength]), or null with
/// nothing to go by.
@riverpod
Future<Duration?> usualLength(Ref ref) async {
  ref.watch(authStateProvider);
  final db = Supabase.instance.client;
  final userId = db.auth.currentUser?.id;
  if (userId == null) return null;

  final data = await db
      .from('workouts')
      .select(_kWorkoutColumns)
      .eq('user_id', userId)
      .eq('status', 'finished')
      .order('finished_at', ascending: false)
      // More than it uses, since it leaves out the implausible ones.
      .limit(30);
  return usualWorkoutLength([for (final row in data) Workout.fromJson(row)]);
}

/// The heaviest set ever finished at each rep count, for the lifts in
/// [workoutId]: what "your best set of 3 yet" has to beat. Worked out by the
/// database (`best_weights_by_reps`), since it covers all of history.
@riverpod
Future<List<RepBest>> repBests(Ref ref, String workoutId) async {
  ref.watch(authStateProvider);
  // Only when its lifts change: logging a set changes the workout too. Joined,
  // because two equal lists don't compare as equal.
  final names = await ref.watch(
    workoutDetailProvider(workoutId).selectAsync(
      (w) => (({for (final e in w.exercises) normalizeExerciseName(e.exerciseName)}.toList())..sort()).join('\n'),
    ),
  );
  if (names.isEmpty) return const [];
  final rows = await Supabase.instance.client
      .rpc('best_weights_by_reps', params: {'p_names': names.split('\n')}) as List;
  return [
    for (final row in rows.cast<Map<String, dynamic>>())
      (
        exerciseName: row['exercise_name'] as String,
        reps: row['reps'] as int,
        weightKg: (row['weight_kg'] as num).toDouble(),
      ),
  ];
}

/// The current maxes a program run's finished sessions used ([runMaxes]),
/// for Program history. Reads only the percentage sets, which are the only
/// ones with a max stored.
@riverpod
Future<List<RunMax>> programRunMaxes(Ref ref, String instanceId) async {
  ref.watch(authStateProvider);
  final db = Supabase.instance.client;
  final userId = db.auth.currentUser?.id;
  if (userId == null) return const [];

  final data = await db
      .from('workouts')
      .select('$_kWorkoutColumns, '
          'workout_exercises(id, workout_id, exercise_id, position, exercises(name), '
          'workout_sets(id, workout_exercise_id, position, weight_mode, status, percentage, resolved_weight_kg, '
          'basis_one_rep_max_kg, basis_one_rep_max_estimated, basis_exercise_id, exercises(name)))')
      .eq('user_id', userId)
      .eq('program_instance_id', instanceId)
      .eq('status', 'finished')
      .eq('workout_exercises.workout_sets.weight_mode', 'percentage');
  return runMaxes([for (final row in data) Workout.fromJson(row)]);
}

/// Re-reads everything here that a workout being finished or deleted can
/// change. A new provider of finished workouts belongs in this list.
/// [repBestsProvider] isn't in it: it belongs to the Finish screen being
/// saved, whose milestones must not change under it.
void invalidateFinishedWorkouts(Ref ref) {
  ref.invalidate(recentWorkoutsProvider);
  ref.invalidate(workoutHistoryProvider);
  ref.invalidate(maxEvidenceWorkoutsProvider);
  ref.invalidate(lastFinishedSessionProvider);
  ref.invalidate(usualLengthProvider);
  ref.invalidate(programRunMaxesProvider);
}
