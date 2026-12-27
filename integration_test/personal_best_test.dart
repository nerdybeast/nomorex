import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/harness.dart';
import 'support/pages/add_pr_page.dart';
import 'support/pages/my_prs_page.dart';
import 'support/pages/shell_page.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('personal bests', () {
    testWidgets('a new PR shows in PR history and as the current max', (
      tester,
    ) async {
      // 'Back Squat' is seeded as a predefined exercise and is the only name
      // containing that substring, so the autocomplete filters to one option.
      const exercise = 'Back Squat';

      await bootSignedIn(tester);

      final shell = ShellPage(tester);
      await shell.waitUntilLoaded();
      await shell.createNew('New personal best');

      final addPr = AddPrPage(tester);
      await addPr.waitUntilLoaded();
      await addPr.selectExercise(exercise);
      // Heavier than any earlier run left behind, or it wouldn't be a PR.
      await addPr.setWeight(await _heaviestKg(exercise) + 5);
      await addPr.setReps(1);
      await addPr.save();

      // Saving pops back to the shell; the PR should now come back from
      // Supabase on the My PRs tab.
      await shell.goToMyPrs();
      final maxes = MyPrsPage(tester);
      await maxes.expectPrCard(exercise);
      await maxes.openHistory(exercise);
      await maxes.expectHistoryWithSameCurrentMax();
    });
  });
}

/// The heaviest weight the signed-in user has saved for [exercise], or 95.
Future<double> _heaviestKg(String exercise) async {
  final rows = await Supabase.instance.client
      .from('personal_bests')
      .select('weight_kg, exercises!inner(name)')
      .eq('exercises.name', exercise)
      .order('weight_kg', ascending: false)
      .limit(1);
  return rows.isEmpty ? 95 : (rows.first['weight_kg'] as num).ceilToDouble();
}
