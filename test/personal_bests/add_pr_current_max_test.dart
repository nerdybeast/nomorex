import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nomorex/core/utils/one_rep_max_formula.dart';
import 'package:nomorex/features/exercises/models/exercise.dart';
import 'package:nomorex/features/exercises/providers/exercises_provider.dart';
import 'package:nomorex/features/personal_bests/models/personal_best.dart';
import 'package:nomorex/features/personal_bests/providers/personal_bests_provider.dart';
import 'package:nomorex/features/personal_bests/screens/add_pr_screen.dart';
import 'package:nomorex/features/profile/providers/profile_provider.dart';

import 'fake_personal_bests.dart';

class _Exercises extends ExercisesNotifier {
  @override
  Future<List<Exercise>> build() async => const [Exercise(id: 'squat', name: 'Back Squat', isPredefined: true)];
}

/// Saves [kg] × [reps], dated today, over [entries].
Future<FakePersonalBests> _save(WidgetTester tester, List<PersonalBest> entries, double kg, {int reps = 1}) async {
  final notifier = FakePersonalBests(entries);
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, _) => const Text('back')),
      GoRoute(
        path: '/add',
        builder: (_, _) => AddPrScreen(exerciseId: 'squat', initialWeightKg: kg, initialReps: reps),
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        personalBestsProvider.overrideWith(() => notifier),
        exercisesProvider.overrideWith(_Exercises.new),
        unitPreferenceProvider.overrideWithValue('kg'),
        oneRepMaxFormulaProvider.overrideWithValue(OneRepMaxFormula.brzycki),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  router.push('/add');
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.byKey(const Key('add_pr_submit')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('add_pr_submit')));
  // Not pumpAndSettle: the form's spinner keeps turning behind a sheet.
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  return notifier;
}

void main() {
  final pr = squatEntry('pr', 140, DateTime(2025, 6, 13));
  final setByHand = squatEntry('cur', 120, DateTime(2026, 1, 12), kind: MaxKind.current);

  testWidgets('a new PR raises the current max without asking', (tester) async {
    final n = await _save(tester, [pr], 145);
    expect(n.added.single.setsCurrentMax, isTrue);
    expect(n.added.single.kind, MaxKind.record);
    expect(find.text('back'), findsOneWidget);
  });

  testWidgets('over a current max set by hand, it asks once the PR is saved', (tester) async {
    final n = await _save(tester, [pr, setByHand], 145);
    expect(n.added.single.setsCurrentMax, isFalse);
    expect(find.text('Use it as your current max too?'), findsOneWidget);
    expect(find.textContaining('You set your current max to 120 kg on Jan 12, 2026.'), findsOneWidget);
    expect(find.text('96 kg'), findsOneWidget);
    expect(find.text('116 kg'), findsOneWidget);

    await tester.tap(find.byKey(const Key('use_as_current_max_use')));
    await tester.pumpAndSettle();
    expect(n.usedAsCurrentMax, ['new-1']);
    expect(find.text('back'), findsOneWidget);
  });

  testWidgets('Keep leaves the current max alone', (tester) async {
    final n = await _save(tester, [pr, setByHand], 145);
    await tester.tap(find.byKey(const Key('use_as_current_max_keep')));
    await tester.pumpAndSettle();
    expect(n.usedAsCurrentMax, isEmpty);
    expect(find.text('back'), findsOneWidget);
  });

  testWidgets('a weight that is no PR is offered as a current max', (tester) async {
    final n = await _save(tester, [pr], 130);
    expect(n.added, isEmpty);
    expect(find.text("This isn't a PR"), findsOneWidget);
    await tester.tap(find.text('Set current max'));
    await tester.pumpAndSettle();
    expect(n.added.single.kind, MaxKind.current);
    expect(find.text('back'), findsOneWidget);
  });

  testWidgets('and Cancel saves nothing and stays', (tester) async {
    final n = await _save(tester, [pr], 130);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(n.added, isEmpty);
    expect(find.byKey(const Key('add_pr_submit')), findsOneWidget);
  });

  testWidgets('past 10 reps it is a PR that cannot set a current max', (tester) async {
    final n = await _save(tester, [pr], 141, reps: 12);
    expect(n.added.single.setsCurrentMax, isFalse);
  });
}
