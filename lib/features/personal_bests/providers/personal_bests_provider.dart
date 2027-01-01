import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/personal_best.dart';
import '../utils/current_max.dart';
import '../../../features/auth/providers/auth_provider.dart';
import '../../workouts/providers/one_rep_max_provider.dart';
import '../../analytics/analytics.dart';
import '../../analytics/providers/analytics_provider.dart';

part 'personal_bests_provider.g.dart';

@Riverpod(keepAlive: true)
class PersonalBestsNotifier extends _$PersonalBestsNotifier {
  @override
  Future<List<PersonalBest>> build() async {
    // Rebuild whenever auth state changes (prevents cross-user data leaks)
    ref.watch(authStateProvider);
    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId == null) return [];

    final data = await Supabase.instance.client
        .from('personal_bests')
        .select('*, exercises(id, name), workout_sets(workout_exercises(workouts(title, program_instance_id)))')
        .eq('user_id', userId)
        .order('updated_at', ascending: false);

    return (data as List)
        .map((e) => PersonalBest.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Saves an entry. [kind] is [MaxKind.record] for Add PR or a PR done in a
  /// workout, [MaxKind.current] for a current max the lifter typed, and
  /// [MaxKind.fromWorkout] for one estimated from a set. Whether it's an
  /// all-time PR is worked out from the numbers (`prRecords()`), not from this.
  ///
  /// It becomes the current max if it's the latest entry, unless
  /// [setsCurrentMax] is false (a PR the lifter kept their current max over).
  /// [currentMaxOn] is the day it becomes the current max, when that's later
  /// than [date]. [sourceWorkoutSetId] is the set it came from, for a record or a
  /// fromWorkout entry. Returns the new row's id.
  Future<String?> addPr({
    required String exerciseId,
    required double weightKg,
    required int reps,
    required DateTime date,
    String? notes,
    MaxKind kind = MaxKind.record,
    bool setsCurrentMax = true,
    DateTime? currentMaxOn,
    String? sourceWorkoutSetId,
  }) async {
    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId == null) return null;

    final row = await Supabase.instance.client
        .from('personal_bests')
        .insert({
          'user_id': userId,
          'exercise_id': exerciseId,
          'weight_kg': weightKg,
          'reps': reps,
          'date': _dateOnly(date),
          'kind': kind.dbValue,
          'sets_current_max': setsCurrentMax,
          if (currentMaxOn != null) 'current_max_on': _dateOnly(currentMaxOn),
          'source_workout_set_id': ?sourceWorkoutSetId,
          if (notes != null && notes.isNotEmpty) 'notes': notes,
        })
        .select('id')
        .single();
    ref.read(analyticsProvider).logEvent(
      kind == MaxKind.record ? AnalyticsEvents.prLogged : AnalyticsEvents.currentMaxSet,
      {'reps': reps},
    );

    await _reload();
    return row['id'] as String?;
  }

  /// Makes a saved PR the current max, from today. For one kept apart when it
  /// was saved, whose own date may be years before the current max's.
  Future<void> useAsCurrentMax(String id) async {
    await Supabase.instance.client
        .from('personal_bests')
        .update({'sets_current_max': true, 'current_max_on': _dateOnly(DateTime.now())}).eq('id', id);
    ref.read(analyticsProvider).logEvent(AnalyticsEvents.currentMaxSet);
    await _reload();
  }

  /// Takes back [entry] as the current max, for Undo: a PR stays in the
  /// history and only stops setting the current max; anything else is
  /// deleted.
  Future<void> undoCurrentMax(PersonalBest entry) async {
    if (entry.kind != MaxKind.record) return deletePr(entry.id);
    await Supabase.instance.client
        .from('personal_bests')
        .update({'sets_current_max': false, 'current_max_on': null}).eq('id', entry.id);
    await _reload();
  }

  /// "Still right?" → Yes: records [entry]'s numbers again as today's
  /// current max, so the lift stops reading as stale. An estimate stays an
  /// estimate, so agreeing with one never makes it a PR. Returns the new row's
  /// id, for Undo ([deletePr]).
  Future<String?> confirmCurrentMax(PersonalBest entry) => addPr(
        exerciseId: entry.exerciseId,
        weightKg: entry.weightKg,
        reps: entry.reps,
        date: DateTime.now(),
        kind: entry.isLifted ? MaxKind.current : MaxKind.fromWorkout,
      );

  /// Uses a suggested current max (#234): saves [weightKg] as a single,
  /// as a [MaxKind.fromWorkout] entry pointing at the logged set that pointed
  /// to it ([sourceWorkoutSetId]), dated today or the day of the workout it
  /// came from ([date]), and the current max from today either way. Returns the new row's id, for
  /// Undo ([deletePr]).
  Future<String?> acceptSuggestedMax({
    required String exerciseId,
    required double weightKg,
    required String sourceWorkoutSetId,
    DateTime? date,
  }) async {
    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId == null) return null;

    final row = await Supabase.instance.client
        .from('personal_bests')
        .insert({
          'user_id': userId,
          'exercise_id': exerciseId,
          'weight_kg': weightKg,
          'reps': 1,
          'date': _dateOnly(date ?? DateTime.now()),
          if (date != null) 'current_max_on': ?_dateOnlyOrNull(currentMaxOnFor(date)),
          'kind': MaxKind.fromWorkout.dbValue,
          'source_workout_set_id': sourceWorkoutSetId,
        })
        .select('id')
        .single();
    ref.read(analyticsProvider).logEvent(AnalyticsEvents.currentMaxSet, {'reps': 1});

    await _reload();
    return row['id'] as String?;
  }

  Future<void> deletePr(String id) => deletePrs([id]);

  /// Deletes several entries at once: a PR with the copies that repeat it
  /// (`withRepeats()`).
  Future<void> deletePrs(List<String> ids) async {
    await Supabase.instance.client.from('personal_bests').delete().inFilter('id', ids);
    await _reload();
  }

  Future<void> _reload() async {
    ref.invalidateSelf();
    ref.invalidate(oneRepMaxProvider);
    ref.invalidate(oneRepMaxByNameProvider);
    await future;
  }

  Future<void> refresh() async {
    ref.invalidateSelf();
    await future;
  }
}

String? _dateOnlyOrNull(DateTime? date) => date == null ? null : _dateOnly(date);

String _dateOnly(DateTime date) => date.toIso8601String().split('T').first;
