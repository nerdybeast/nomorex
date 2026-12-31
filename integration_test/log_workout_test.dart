import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/harness.dart';
import 'support/pages/log_workout_page.dart';
import 'support/pages/shell_page.dart';

SupabaseClient get _db => Supabase.instance.client;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets("a workout already done is saved as finished, on yesterday's date, without being started", (tester) async {
    await bootSignedIn(tester);
    final shell = ShellPage(tester);
    await shell.waitUntilLoaded();
    // Its own exercise and name, so runs on a used stack keep apart.
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final exercise = 'E2E Logged Lift $stamp';
    final title = 'E2E logged $stamp';

    final page = LogWorkoutPage(tester);
    await shell.createNew('Log a finished workout');
    await page.createExercise(exercise);
    await page.addTwoSets();
    await page.goToSave();
    await page.fill(title: title, sessionNotes: 'Felt good');
    final yesterday = DateTime.now().subtract(const Duration(days: 1));
    await page.chooseYesterday();
    await page.submit();

    final row = await _db
        .from('workouts')
        .select('status, date, started_at, finished_at, session_notes, workout_exercises(workout_sets(*))')
        .eq('title', title)
        .eq('status', 'finished')
        .single();
    expect(row['date'], yesterday.toIso8601String().split('T').first);
    expect(row['session_notes'], 'Felt good');
    expect(DateTime.parse(row['finished_at']).isAfter(DateTime.parse(row['started_at'])), isTrue);

    final sets = [...((row['workout_exercises'] as List).single['workout_sets'] as List)]
      ..sort((a, b) => (a['position'] as int).compareTo(b['position'] as int));
    expect(sets, hasLength(2));
    for (final s in sets) {
      expect(s['status'], 'done');
      expect(s['logged_at'], isNotNull);
      expect(s['actual_weight_kg'], greaterThan(0));
    }
    // The effort answer belongs to the last set alone.
    expect(sets.first['actual_rpe'], isNull);
    expect(sets.last['actual_rpe'], 9);

    await page.viewSaved(title);
    await waitFor(tester, find.text('Felt good'));
  });
}
