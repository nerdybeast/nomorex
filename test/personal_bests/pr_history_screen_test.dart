import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nomorex/core/theme/app_theme.dart';
import 'package:nomorex/core/utils/one_rep_max_formula.dart';
import 'package:nomorex/features/exercises/models/exercise.dart';
import 'package:nomorex/features/exercises/providers/exercises_provider.dart';
import 'package:nomorex/features/personal_bests/models/personal_best.dart';
import 'package:nomorex/features/personal_bests/providers/personal_bests_provider.dart';
import 'package:nomorex/features/personal_bests/screens/pr_history_screen.dart';
import 'package:nomorex/features/profile/providers/profile_provider.dart';

import 'fake_personal_bests.dart';

class _Exercises extends ExercisesNotifier {
  @override
  Future<List<Exercise>> build() async => const [Exercise(id: 'squat', name: 'Back Squat', isPredefined: true)];
}

Future<void> _pump(
  WidgetTester tester,
  FakePersonalBests notifier, {
  Size size = const Size(390, 1400),
  ThemeData? theme,
  String unit = 'kg',
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final router = GoRouter(
    initialLocation: '/history',
    routes: [
      GoRoute(path: '/history', builder: (_, _) => const PrHistoryScreen(exerciseId: 'squat')),
      GoRoute(path: '/prs/add', builder: (_, state) => Text('add:${state.uri.query}')),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        personalBestsProvider.overrideWith(() => notifier),
        exercisesProvider.overrideWith(_Exercises.new),
        unitPreferenceProvider.overrideWithValue(unit),
        oneRepMaxFormulaProvider.overrideWithValue(OneRepMaxFormula.brzycki),
      ],
      child: MaterialApp.router(routerConfig: router, theme: theme),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _rows() => find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('pr_record_'));
Finder _in(Key key, String text) => find.descendant(of: find.byKey(key), matching: find.textContaining(text));

const _current = Key('current_max');
const _allTime = Key('pr_history_all_time');

void main() {
  final pr2024 = squatEntry('a', 130, DateTime(2024, 3, 12));
  final pr2025 = squatEntry('b', 140, DateTime(2025, 6, 13), notes: 'Belt only.', sourceWorkoutTitle: 'Squat Day');
  final current = squatEntry('c', 120, DateTime(2026, 12, 12), kind: MaxKind.current);

  testWidgets('lists only the times the best was beaten, newest first', (tester) async {
    await _pump(tester, FakePersonalBests([pr2024, pr2025, current]));

    expect(find.text('PR history'), findsOneWidget);
    expect(find.text('Every time you beat your best'), findsOneWidget);
    expect(_rows(), findsNWidgets(2));
    expect(tester.widget(_rows().first).key, const ValueKey('pr_record_b'));
    expect(find.text('+10 kg'), findsOneWidget);
    expect(find.text('First PR'), findsOneWidget);
    expect(find.text('1 rep · Jun 13, 2025 · Squat Day'), findsOneWidget);
    expect(find.text('Belt only.'), findsOneWidget);
  });

  testWidgets('the current max is its own section, below the PR and with no button', (tester) async {
    await _pump(tester, FakePersonalBests([pr2024, pr2025, current]));

    expect(_in(_allTime, '140 kg'), findsOneWidget);
    expect(_in(_current, '120 kg'), findsOneWidget);
    expect(_in(_current, 'Set Dec 12, 2026'), findsOneWidget);
    expect(find.descendant(of: find.byKey(_current), matching: find.byType(FilledButton)), findsNothing);
    expect(tester.getTopLeft(find.byKey(_current)).dy, greaterThan(tester.getBottomLeft(find.byKey(const Key('pr_history_add'))).dy));
    expect(tester.getSize(find.byKey(const Key('pr_history_update_max'))).height, greaterThanOrEqualTo(48));
    expect(
      tester.getSemantics(find.byKey(const Key('pr_history_update_max'))),
      isSemantics(isButton: true, hasTapAction: true, label: 'Current max\n120 kg\nUpdate current max\nSet Dec 12, 2026'),
    );
  });

  testWidgets('a lift with no current max keeps a button to set one', (tester) async {
    await _pump(tester, FakePersonalBests([squatEntry('f', 100, DateTime(2026, 1, 5), reps: 15)]));

    expect(_in(_current, 'Not set yet'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Set'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('update_max_weight')), findsOneWidget);
  });

  testWidgets('a current max that beat the best is a PR as well', (tester) async {
    await _pump(tester, FakePersonalBests([pr2025, squatEntry('d', 145, DateTime(2026, 12, 20), kind: MaxKind.current)]));

    expect(_in(_allTime, '145 kg'), findsOneWidget);
    expect(find.byKey(const ValueKey('pr_record_d')), findsOneWidget);
    expect(_in(_current, 'Same as your PR'), findsOneWidget);
  });

  testWidgets('an estimate over the PR says where it came from and is no PR', (tester) async {
    await _pump(tester, FakePersonalBests([pr2025, squatEntry('e', 138, DateTime(2026, 12, 26), reps: 3)]));

    expect(_rows(), findsOneWidget);
    expect(_in(_current, '(est.)'), findsOneWidget);
    expect(_in(_current, 'Estimated from 138 kg × 3 · Dec 26, 2026'), findsOneWidget);
  });

  for (final (name, size) in [('phone', const Size(390, 1400)), ('wide', const Size(1200, 1400))]) {
    testWidgets("What's the difference? explains the two numbers ($name)", (tester) async {
      await _pump(tester, FakePersonalBests([pr2025, current]), size: size);
      expect(find.text('Current max vs. All-time PR.'), findsOneWidget);

      await tester.tap(find.byKey(const Key('max_vs_pr_link')));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), name == 'phone' ? findsOneWidget : findsNothing);
      expect(find.text('Current max: what you can lift now'), findsOneWidget);
      expect(find.text("All-time PR: the most you've ever lifted"), findsOneWidget);

      await tester.tap(find.byKey(const Key('max_vs_pr_info_done')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('max_vs_pr_info')), findsNothing);
    });
  }

  testWidgets('Add PR starts from the all-time PR', (tester) async {
    await _pump(tester, FakePersonalBests([pr2025, current]));
    await tester.tap(find.byKey(const Key('pr_history_add')));
    await tester.pumpAndSettle();
    expect(find.text('add:exerciseId=squat&weightKg=140.0&reps=1'), findsOneWidget);
  });

  testWidgets('no PR yet explains what to add', (tester) async {
    await _pump(tester, FakePersonalBests());
    expect(find.text('Back Squat'), findsOneWidget);
    expect(find.byKey(const Key('pr_history_empty')), findsOneWidget);
    await tester.tap(find.text('Add your first PR'));
    await tester.pumpAndSettle();
    expect(find.text('add:exerciseId=squat'), findsOneWidget);
  });

  group('delete', () {
    testWidgets('shows both numbers that change, and takes the copy with it', (tester) async {
      final copy = squatEntry('copy', 140, DateTime(2026, 12, 1), kind: MaxKind.current);
      final notifier = FakePersonalBests([pr2024, pr2025, copy]);
      await _pump(tester, notifier);

      await tester.tap(find.byTooltip('Delete 140 kg × 1'));
      await tester.pumpAndSettle();
      expect(find.text('Delete this PR?'), findsOneWidget);
      expect(find.textContaining('This removes 140 kg × 1 rep from Jun 13, 2025.'), findsOneWidget);
      expect(find.text('140 kg × 1 → 130 kg × 1'), findsOneWidget);
      expect(find.text('140 kg → 130 kg'), findsOneWidget);
      expect(find.text('Loads in your programs follow it.'), findsOneWidget);

      await tester.tap(find.text('Delete PR'));
      await tester.pumpAndSettle();
      expect(notifier.deleted, ['b', 'copy']);
    });

    testWidgets('an old PR changes neither number, and Cancel keeps it', (tester) async {
      final notifier = FakePersonalBests([pr2024, pr2025]);
      await _pump(tester, notifier);
      await tester.ensureVisible(find.byTooltip('Delete 130 kg × 1'));
      await tester.tap(find.byTooltip('Delete 130 kg × 1'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pr_delete_changes')), findsNothing);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(notifier.deleted, isEmpty);
    });
  });

  group('Update current max', () {
    Future<void> enter(WidgetTester tester, String weight) async {
      await tester.tap(find.byKey(const Key('pr_history_update_max')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(of: find.byKey(const Key('update_max_weight')), matching: find.byType(TextField)),
        weight,
      );
      await tester.pumpAndSettle();
    }

    testWidgets('says when the weight is a new all-time PR, and Undo takes it back', (tester) async {
      final notifier = FakePersonalBests([pr2025, current]);
      await _pump(tester, notifier);

      await enter(tester, '135');
      expect(find.text('Your all-time PR stays 140 kg × 1.'), findsOneWidget);
      await enterAgain(tester, '145');
      expect(find.text("That's a new all-time PR"), findsOneWidget);
      await tester.tap(find.byKey(const Key('update_max_save')));
      await tester.pumpAndSettle();

      expect(notifier.added.single.kind, MaxKind.current);
      expect(find.byKey(const ValueKey('pr_record_new-1')), findsOneWidget);
      expect(find.textContaining('145 kg × 1 is your new all-time PR'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(notifier.deleted, ['new-1']);
    });

    testWidgets('never starts from an estimate, which was not lifted', (tester) async {
      final notifier =
          FakePersonalBests([pr2025, squatEntry('e', 150, DateTime(2026, 12, 26), kind: MaxKind.fromWorkout)]);
      await _pump(tester, notifier);
      await tester.tap(find.byKey(const Key('pr_history_update_max')));
      await tester.pumpAndSettle();
      final field = tester.widget<TextField>(
        find.descendant(of: find.byKey(const Key('update_max_weight')), matching: find.byType(TextField)),
      );
      expect(field.controller!.text, '140');
    });
  });

  for (final (name, theme) in [('light', AppTheme.light()), ('dark', AppTheme.dark())]) {
    for (final (width, size) in [('phone', const Size(360, 800)), ('wide', const Size(1200, 900))]) {
      testWidgets('lays out on a $width window, $name', (tester) async {
        await _pump(
          tester,
          FakePersonalBests([pr2024, pr2025, squatEntry('e', 138, DateTime(2026, 12, 26), reps: 3)]),
          size: size,
          theme: theme,
          unit: 'both',
        );
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('pr_history_update_max')), findsOneWidget);
      });
    }
  }
}

Future<void> enterAgain(WidgetTester tester, String weight) async {
  await tester.enterText(
    find.descendant(of: find.byKey(const Key('update_max_weight')), matching: find.byType(TextField)),
    weight,
  );
  await tester.pumpAndSettle();
}
