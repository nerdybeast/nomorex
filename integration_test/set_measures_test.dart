import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/harness.dart';
import 'support/pages/set_logging_page.dart';
import 'support/pages/shell_page.dart';

SupabaseClient get _db => Supabase.instance.client;

/// A started workout of two custom exercises: a bike for 15 calories (no
/// load), unlogged so the finish fills it, and a row of 500 m for time,
/// plus one calories set to log by hand. Built through the API: authoring
/// these sets is covered by widget tests. Named per run, so a stack this
/// suite has used before keeps its old ones apart.
Future<({String workoutId, String bikeLogged, String bikeUnlogged, String row})> _workout() async {
  final userId = _db.auth.currentUser!.id;
  final stamp = DateTime.now().millisecondsSinceEpoch;
  Future<String> exercise(String name) async =>
      (await _db.from('exercises').insert({'name': '$name $stamp', 'user_id': userId, 'is_predefined': false}).select('id').single())['id']
          as String;
  final workout = await _db
      .from('workouts')
      .insert({'user_id': userId, 'title': 'E2E conditioning $stamp', 'date': DateTime.now().toIso8601String().split('T').first})
      .select('id')
      .single();
  final workoutId = workout['id'] as String;
  Future<String> workoutExercise(String exerciseId, int position) async => (await _db
          .from('workout_exercises')
          .insert({'workout_id': workoutId, 'user_id': userId, 'exercise_id': exerciseId, 'position': position})
          .select('id')
          .single())['id'] as String;
  final bike = await workoutExercise(await exercise('E2E Bike'), 0);
  final row = await workoutExercise(await exercise('E2E Row'), 1);
  final sets = await _db.from('workout_sets').insert([
    for (final (i, we) in [(0, bike), (1, bike)])
      {'workout_exercise_id': we, 'user_id': userId, 'position': i, 'weight_mode': 'none', 'measure': 'calories', 'target_amount': 15},
    {
      'workout_exercise_id': row,
      'user_id': userId,
      'position': 0,
      'weight_mode': 'none',
      'measure': 'distance',
      'target_amount': 500,
      'score_measure': 'time',
    },
  ]).select('id, position, workout_exercise_id');
  String idOf(String we, int pos) =>
      sets.firstWhere((s) => s['workout_exercise_id'] == we && s['position'] == pos)['id'] as String;
  await _db.rpc('start_workout_session', params: {'p_workout_id': workoutId});
  return (workoutId: workoutId, bikeLogged: idOf(bike, 0), bikeUnlogged: idOf(bike, 1), row: idOf(row, 0));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('calories and distance-for-time sets log and finish with what the Finish screen showed', (tester) async {
    await bootSignedIn(tester);
    await ShellPage(tester).waitUntilLoaded();
    final w = await _workout();
    final page = SetLoggingPage(tester);

    await page.openWorkout(w.workoutId, firstSetId: w.bikeLogged);
    await page.logSet(w.bikeLogged, values: {'log_set_calories': '18'});
    await page.openFinish(w.workoutId);
    // The row's time isn't recorded yet: the Finish screen asks for it.
    await waitFor(tester, SetLoggingPage.needsScore);

    await page.openWorkout(w.workoutId, firstSetId: w.bikeLogged);
    await page.logSet(w.row, values: {'log_set_time': '1:42'});
    await page.openFinish(w.workoutId);
    expect(SetLoggingPage.needsScore, findsNothing);
    expect(find.text('500 m · 1:42'), findsOneWidget);
    await page.finish();

    final rows = await _db
        .from('workout_sets')
        .select('id, status, actual_calories, actual_distance_m, actual_duration_s, actual_reps, actual_weight_kg')
        .inFilter('id', [w.bikeLogged, w.bikeUnlogged, w.row]);
    Map<String, dynamic> row(String id) => rows.firstWhere((r) => r['id'] == id);
    expect(row(w.bikeLogged)['actual_calories'], 18);
    // Nobody logged it: saved as prescribed.
    expect(row(w.bikeUnlogged)['status'], 'done');
    expect(row(w.bikeUnlogged)['actual_calories'], 15);
    expect(row(w.row)['actual_distance_m'], 500);
    expect(row(w.row)['actual_duration_s'], 102);
    for (final r in rows) {
      expect(r['actual_weight_kg'], isNull);
      expect(r['actual_reps'], isNull);
    }
  });
}
