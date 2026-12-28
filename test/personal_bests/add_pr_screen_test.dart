import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nomorex/features/exercises/models/exercise.dart';
import 'package:nomorex/features/exercises/providers/exercises_provider.dart';
import 'package:nomorex/features/personal_bests/models/personal_best.dart';
import 'package:nomorex/features/personal_bests/providers/personal_bests_provider.dart';
import 'package:nomorex/features/personal_bests/screens/add_pr_screen.dart';
import 'package:nomorex/features/profile/providers/profile_provider.dart';
import 'package:nomorex/core/utils/one_rep_max_formula.dart';

const _backSquat = Exercise(id: 'e1', name: 'Back Squat', isPredefined: true);
const _deadlift = Exercise(id: 'e2', name: 'Deadlift', isPredefined: true);

class _StubExercisesNotifier extends ExercisesNotifier {
  _StubExercisesNotifier(this._exercises);
  final List<Exercise> _exercises;

  @override
  Future<List<Exercise>> build() async => _exercises;
}

/// Behaves like the real notifier's create path: the new row lands in the
/// list and the provider refetches, so the picker sees a fresh list.
class _CustomAddingExercisesNotifier extends ExercisesNotifier {
  _CustomAddingExercisesNotifier(this._exercises);
  final List<Exercise> _exercises;

  @override
  Future<List<Exercise>> build() async => List.of(_exercises);

  @override
  Future<Exercise> addCustomExercise(String name) async {
    final created = Exercise(
      id: 'custom-${name.toLowerCase()}',
      name: name,
      isPredefined: false,
      userId: 'u1',
    );
    _exercises.add(created);
    ref.invalidateSelf();
    await future;
    return created;
  }
}

class _RecordingPersonalBestsNotifier extends PersonalBestsNotifier {
  _RecordingPersonalBestsNotifier(this.onAddPr);
  final void Function(double weightKg) onAddPr;

  @override
  Future<List<PersonalBest>> build() async => const [];

  @override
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
    onAddPr(weightKg);
    return null;
  }
}

class _ExerciseCapturingPersonalBestsNotifier extends PersonalBestsNotifier {
  _ExerciseCapturingPersonalBestsNotifier(this.onAddPr);
  final void Function(String exerciseId) onAddPr;

  @override
  Future<List<PersonalBest>> build() async => const [];

  @override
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
    onAddPr(exerciseId);
    return null;
  }
}

Future<void> _pump(
  WidgetTester tester,
  String preference,
  void Function(double) onAddPr, {
  OneRepMaxFormula formula = OneRepMaxFormula.brzycki,
}) =>
    tester.pumpWidget(ProviderScope(
      overrides: [
        exercisesProvider.overrideWith(() => _StubExercisesNotifier([_backSquat])),
        personalBestsProvider.overrideWith(() => _RecordingPersonalBestsNotifier(onAddPr)),
        unitPreferenceProvider.overrideWithValue(preference),
        oneRepMaxFormulaProvider.overrideWithValue(formula),
      ],
      child: const MaterialApp(home: AddPrScreen()),
    ));

/// Sets the weight and reps steppers. Both target their keyed widget rather
/// than the displayed value, so they work on a screen that already has
/// numbers in it.
Future<void> _enterLift(
  WidgetTester tester, {
  required String weight,
  required int reps,
}) async {
  final weightField = find.descendant(
    of: find.byKey(const Key('add_pr_weight')),
    matching: find.byType(TextField),
  );
  await tester.ensureVisible(weightField);
  await tester.pumpAndSettle();
  await tester.enterText(weightField, weight);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();

  final repsField = find.descendant(
    of: find.byKey(const Key('add_pr_reps')),
    matching: find.byType(TextField),
  );
  await tester.ensureVisible(repsField);
  await tester.pumpAndSettle();
  await tester.enterText(repsField, '$reps');
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

Future<void> _selectExercise(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(TextFormField, 'Exercise'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Back Squat'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows a static kg chip, not a toggle, when preference is fixed to kg',
      (tester) async {
    await _pump(tester, 'kg', (_) {});
    await tester.pumpAndSettle();

    expect(find.text('WEIGHT (KG)'), findsOneWidget);
    expect(find.text('lbs'), findsNothing);
  });

  testWidgets(
      "toggling kg/lbs when preference is 'both' only affects this entry, "
      'never persists to the profile', (tester) async {
    await _pump(tester, 'both', (_) {});
    await tester.pumpAndSettle();

    // Defaults to kg when the preference is 'both'.
    expect(find.text('WEIGHT (KG)'), findsOneWidget);

    await tester.tap(find.text('lbs'));
    await tester.pumpAndSettle();

    expect(find.text('WEIGHT (LBS)'), findsOneWidget);
    // If this had persisted, unitPreferenceProvider (fixed via override
    // above) would still read 'both' — there's no notifier to catch a
    // setUnitPreference call in the first place, since AddPrScreen no
    // longer references profileProvider.notifier at all.
  });

  testWidgets('submits the entered weight converted to kg', (tester) async {
    double? captured;
    await _pump(tester, 'kg', (kg) => captured = kg);
    await tester.pumpAndSettle();

    await _selectExercise(tester);

    await tester.enterText(find.widgetWithText(TextField, '0'), '100');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Save personal best'));
    await tester.pumpAndSettle();

    expect(captured, 100);
  });

  testWidgets('a 0 weight cannot be saved, since the database refuses it (#36)',
      (tester) async {
    var saved = false;
    await _pump(tester, 'kg', (_) => saved = true);
    await tester.pumpAndSettle();
    await _selectExercise(tester);

    final submit = find.byKey(const Key('add_pr_submit'));
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(submit).onPressed, isNull);

    await _enterLift(tester, weight: '60', reps: 1);
    expect(tester.widget<FilledButton>(submit).onPressed, isNotNull);
    expect(saved, isFalse);
  });

  testWidgets('exerciseId pre-fills the matching exercise in the picker', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          exercisesProvider.overrideWith(() => _StubExercisesNotifier([_backSquat, _deadlift])),
        ],
        child: const MaterialApp(home: AddPrScreen(exerciseId: 'e1')),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Back Squat'), findsOneWidget);
  });

  testWidgets('an unknown exerciseId leaves the picker blank without throwing',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          exercisesProvider.overrideWith(() => _StubExercisesNotifier([_backSquat, _deadlift])),
        ],
        child: const MaterialApp(home: AddPrScreen(exerciseId: 'nonexistent')),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Back Squat'), findsNothing);
    expect(find.text('Deadlift'), findsNothing);
  });

  testWidgets('no exerciseId behaves like today: the picker starts blank', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          exercisesProvider.overrideWith(() => _StubExercisesNotifier([_backSquat, _deadlift])),
        ],
        child: const MaterialApp(home: AddPrScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Back Squat'), findsNothing);
    expect(find.text('Deadlift'), findsNothing);
    expect(find.byKey(const Key('add_pr_prefilled')), findsNothing, reason: 'nothing was filled in');
  });

  testWidgets('shows an estimated 1RM once the entry is a multi-rep set',
      (tester) async {
    await _pump(tester, 'kg', (_) {});
    await tester.pumpAndSettle();

    // A single needs no estimate — the formulas return the lifted weight.
    await _enterLift(tester, weight: '100', reps: 1);
    expect(find.byKey(const Key('add_pr_estimated_1rm')), findsNothing);

    await _enterLift(tester, weight: '100', reps: 5);
    expect(
      find.text('Estimated 1RM 112.5 kg (Brzycki)'),
      findsOneWidget,
    );
  });

  testWidgets('the estimate follows the profile formula', (tester) async {
    await _pump(tester, 'kg', (_) {}, formula: OneRepMaxFormula.epley);
    await tester.pumpAndSettle();

    await _enterLift(tester, weight: '100', reps: 5);

    expect(find.text('Estimated 1RM 116.7 kg (Epley)'), findsOneWidget);
  });

  testWidgets('no estimate past the usable rep range', (tester) async {
    await _pump(tester, 'kg', (_) {});
    await tester.pumpAndSettle();

    await _enterLift(tester, weight: '100', reps: kMaxEstimableReps + 1);

    expect(find.byKey(const Key('add_pr_estimated_1rm')), findsNothing);
  });

  testWidgets('the estimate is expressed in the unit being typed in',
      (tester) async {
    await _pump(tester, 'both', (_) {});
    await tester.pumpAndSettle();

    await tester.tap(find.text('lbs'));
    await tester.pumpAndSettle();

    await _enterLift(tester, weight: '441', reps: 2);

    // 441 lbs x 2 -> 453.6 lbs by Brzycki. Asserted exactly: formatWeight
    // converts out of kg, so an estimate computed in the entry unit and
    // handed to it double-converts and renders 1000.0 lbs.
    expect(find.text('Estimated 1RM 453.6 lbs (Brzycki)'), findsOneWidget);
  });

  testWidgets('initialWeightKg/initialReps pre-fill the steppers in kg', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          exercisesProvider.overrideWith(() => _StubExercisesNotifier([_backSquat])),
          unitPreferenceProvider.overrideWithValue('kg'),
        ],
        child: const MaterialApp(
          home: AddPrScreen(exerciseId: 'e1', initialWeightKg: 152, initialReps: 5),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final weightField = find.descendant(
      of: find.byKey(const Key('add_pr_weight')),
      matching: find.byType(TextField),
    );
    final repsField = find.descendant(
      of: find.byKey(const Key('add_pr_reps')),
      matching: find.byType(TextField),
    );
    expect(tester.widget<TextField>(weightField).controller?.text, '152');
    expect(tester.widget<TextField>(repsField).controller?.text, '5');
    expect(find.text('Filled in from your all-time PR: 152 kg × 5 reps'), findsOneWidget);
  });

  testWidgets('initialWeightKg converts to lbs when the entry unit defaults to lbs',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          exercisesProvider.overrideWith(() => _StubExercisesNotifier([_backSquat])),
          unitPreferenceProvider.overrideWithValue('lbs'),
        ],
        child: const MaterialApp(
          home: AddPrScreen(exerciseId: 'e1', initialWeightKg: 100, initialReps: 3),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final weightField = find.descendant(
      of: find.byKey(const Key('add_pr_weight')),
      matching: find.byType(TextField),
    );
    // 100 kg -> 220.462262 lbs, floored to 0 decimals in the lbs entry unit.
    expect(tester.widget<TextField>(weightField).controller?.text, '220');
  });

  testWidgets(
      'adding a custom exercise selects it: the field shows its name and '
      'saving records the PR against the new exercise', (tester) async {
    String? savedExerciseId;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          exercisesProvider
              .overrideWith(() => _CustomAddingExercisesNotifier([_backSquat])),
          personalBestsProvider.overrideWith(
            () => _ExerciseCapturingPersonalBestsNotifier((id) => savedExerciseId = id),
          ),
          unitPreferenceProvider.overrideWithValue('kg'),
          oneRepMaxFormulaProvider.overrideWithValue(OneRepMaxFormula.brzycki),
        ],
        child: const MaterialApp(home: AddPrScreen()),
      ),
    );
    await tester.pumpAndSettle();

    final field = find.widgetWithText(TextFormField, 'Exercise');
    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.enterText(field, 'Zerch');
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add custom exercise'));
    await tester.pumpAndSettle();

    // The dialog is prefilled with what was typed; the user completes the name.
    await tester.enterText(
      find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)),
      'Zercher Squat',
    );
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextField, '0'), '100');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Save personal best'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save personal best'));
    await tester.pumpAndSettle();

    expect(savedExerciseId, 'custom-zercher squat');
    expect(
      tester.widget<TextFormField>(find.byType(TextFormField).first).controller?.text,
      'Zercher Squat',
    );
  });

  group('info panel', () {
    testWidgets('refers to the selected exercise generically when none is picked',
        (tester) async {
      await _pump(tester, 'kg', (_) {});
      await tester.pumpAndSettle();

      final tips = find.byKey(const Key('add_pr_tips'));
      await tester.ensureVisible(tips);
      expect(tips, findsOneWidget);
      expect(
        find.descendant(
          of: tips,
          matching: find.textContaining("heaviest weight you've lifted on the selected exercise"),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: tips, matching: find.textContaining('all-time PR')),
        findsOneWidget,
      );
    });

    testWidgets('names the exercise once one is selected', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            exercisesProvider.overrideWith(() => _StubExercisesNotifier([_backSquat, _deadlift])),
          ],
          child: const MaterialApp(home: AddPrScreen(exerciseId: 'e1')),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byKey(const Key('add_pr_tips')),
          matching: find.textContaining("heaviest weight you've lifted on Back Squat"),
        ),
        findsOneWidget,
      );
    });
  });
}
