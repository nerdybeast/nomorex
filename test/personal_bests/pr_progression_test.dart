import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nomorex/core/utils/one_rep_max_formula.dart';
import 'package:nomorex/features/personal_bests/models/personal_best.dart';
import 'package:nomorex/features/personal_bests/widgets/pr_progression.dart';

PersonalBest _pr(double weightKg, int reps, DateTime date, {MaxKind kind = MaxKind.record}) => PersonalBest(
      id: '$weightKg-$reps-$date',
      userId: 'u1',
      exerciseId: 'e1',
      exerciseName: 'Tall Clean',
      weightKg: weightKg,
      reps: reps,
      date: date,
      updatedAt: date,
      kind: kind,
    );

final _now = DateTime(2026, 12, 27);

Future<void> _pump(WidgetTester tester, List<PersonalBest> entries, {String unit = 'kg', DateTime? now}) =>
    tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            child: PrProgression(
              entries: entries,
              formula: OneRepMaxFormula.brzycki,
              unitPreference: unit,
              now: now ?? _now,
            ),
          ),
        ),
      ),
    );

const _chart = Key('pr_progression_chart');
const _hint = Key('pr_progression_hint');

void main() {
  testWidgets('one PR says when the graph starts', (tester) async {
    await _pump(tester, [_pr(50, 1, DateTime(2026, 1, 1))]);

    expect(find.byKey(_chart), findsNothing);
    expect(tester.widget<Text>(find.byKey(_hint)).data, 'Your graph starts with your next PR.');
  });

  testWidgets('two PRs draw the PR line alone', (tester) async {
    await _pump(tester, [_pr(50, 1, DateTime(2026, 1, 1)), _pr(55, 1, DateTime(2026, 2, 1))]);

    expect(find.byKey(_chart), findsOneWidget);
    expect(find.text('All-time PR'), findsOneWidget);
    expect(find.text('Current max'), findsNothing);
  });

  testWidgets('one PR with a different current max draws both', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, [
      _pr(75, 1, DateTime(2024, 12, 5)),
      _pr(60, 1, DateTime(2026, 11, 2), kind: MaxKind.current),
    ]);

    expect(find.text('Current max'), findsOneWidget);
    expect(find.bySemanticsLabel('Graph: your all-time PR is 75 kg. Your current max is 60 kg.'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('PRs all entered today wait for another day', (tester) async {
    await _pump(tester, [_pr(50, 1, _now), _pr(60, 1, _now)]);
    expect(find.byKey(_hint), findsOneWidget);
  });

  for (final unit in ['kg', 'lbs', 'both']) {
    testWidgets('paints in $unit', (tester) async {
      await _pump(
        tester,
        [
          _pr(50, 1, DateTime(2022, 10, 19)),
          _pr(75, 1, DateTime(2024, 12, 5)),
          _pr(60, 3, DateTime(2026, 11, 2), kind: MaxKind.fromWorkout),
        ],
        unit: unit,
      );
      expect(find.byKey(_chart), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
