import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/harness.dart';
import 'support/pages/focus_mode_page.dart';
import 'support/pages/shell_page.dart';

SupabaseClient get _db => Supabase.instance.client;

/// A started workout of two sets of 5 at 60 kg, built through the API and
/// named per run.
Future<({String workoutId, String first, String second})> _workout() async {
  final userId = _db.auth.currentUser!.id;
  final stamp = DateTime.now().millisecondsSinceEpoch;
  Future<String> insert(String table, Map<String, Object?> row) async =>
      (await _db.from(table).insert({...row, 'user_id': userId}).select('id').single())['id'] as String;
  final exercise = await insert('exercises', {'name': 'E2E Focus $stamp', 'is_predefined': false});
  final workout = await insert('workouts', {
    'title': 'E2E focus $stamp',
    'date': DateTime.now().toIso8601String().split('T').first,
  });
  final we = await insert('workout_exercises', {'workout_id': workout, 'exercise_id': exercise, 'position': 0});
  Future<String> set(int position) => insert('workout_sets', {
        'workout_exercise_id': we,
        'position': position,
        'weight_mode': 'absolute',
        'absolute_weight_kg': 60,
        'target_reps': 5,
      });
  final first = await set(0);
  final second = await set(1);
  await _db.rpc('start_workout_session', params: {'p_workout_id': workout});
  return (workoutId: workout, first: first, second: second);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('focus mode logs sets that the workout then shows, and picks up where it left off', (tester) async {
    await bootSignedIn(tester);
    await ShellPage(tester).waitUntilLoaded();
    final w = await _workout();
    final page = FocusModePage(tester);

    await page.openWorkout(w.workoutId);
    await page.enter(expectSet: w.first);
    await page.logAndExpect(FocusModePage.showing(w.second));

    await page.leave();
    await waitFor(tester, find.descendant(of: FocusModePage.logChip(w.first), matching: find.text('Done')));
    expect(find.descendant(of: FocusModePage.logChip(w.second), matching: find.text('Log')), findsOneWidget);
    final row = await _db.from('workout_sets').select('status, actual_reps, actual_weight_kg').eq('id', w.first).single();
    expect(row, {'status': 'done', 'actual_reps': 5, 'actual_weight_kg': 60});

    await page.enter(expectSet: w.second);
    await page.logAndExpect(FocusModePage.finishSave);
  });
}
