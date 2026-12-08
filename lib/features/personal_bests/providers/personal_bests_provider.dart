import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/personal_best.dart';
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
        .select('*, exercises(id, name)')
        .eq('user_id', userId)
        .order('updated_at', ascending: false);

    return (data as List)
        .map((e) => PersonalBest.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Saves an entry. [kind] is [MaxKind.record] for a real personal best
  /// (Add PR) and [MaxKind.current] for "what I can lift now" (Update current
  /// max). Returns the new row's id.
  Future<String?> addPr({
    required String exerciseId,
    required double weightKg,
    required int reps,
    required DateTime date,
    String? notes,
    MaxKind kind = MaxKind.record,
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
          'date': date.toIso8601String().split('T').first, // date only
          'kind': kind.dbValue,
          if (notes != null && notes.isNotEmpty) 'notes': notes,
        })
        .select('id')
        .single();
    ref.read(analyticsProvider).logEvent(
      kind == MaxKind.record ? AnalyticsEvents.prLogged : AnalyticsEvents.currentMaxSet,
      {'reps': reps},
    );

    ref.invalidateSelf();
    ref.invalidate(oneRepMaxProvider);
    ref.invalidate(oneRepMaxByNameProvider);
    await future;
    return row['id'] as String?;
  }

  /// "Still right?" → Yes: records [entry]'s numbers again as today's
  /// current max, so the lift stops reading as stale. Returns the new row's
  /// id, for Undo ([deletePr]).
  Future<String?> confirmCurrentMax(PersonalBest entry) => addPr(
        exerciseId: entry.exerciseId,
        weightKg: entry.weightKg,
        reps: entry.reps,
        date: DateTime.now(),
        kind: MaxKind.current,
      );

  /// Uses a suggested current max (#234): saves [weightKg] as a single,
  /// dated today, as a [MaxKind.fromWorkout] entry pointing at the logged set
  /// that pointed to it ([sourceWorkoutSetId]). Returns the new row's id, for
  /// Undo ([deletePr]).
  Future<String?> acceptSuggestedMax({
    required String exerciseId,
    required double weightKg,
    required String sourceWorkoutSetId,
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
          'date': DateTime.now().toIso8601String().split('T').first,
          'kind': MaxKind.fromWorkout.dbValue,
          'source_workout_set_id': sourceWorkoutSetId,
        })
        .select('id')
        .single();
    ref.read(analyticsProvider).logEvent(AnalyticsEvents.currentMaxSet, {'reps': 1});

    ref.invalidateSelf();
    ref.invalidate(oneRepMaxProvider);
    ref.invalidate(oneRepMaxByNameProvider);
    await future;
    return row['id'] as String?;
  }

  Future<void> deletePr(String id) async {
    await Supabase.instance.client.from('personal_bests').delete().eq('id', id);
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
