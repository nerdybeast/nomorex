import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nomorex/core/utils/weight_converter.dart';
import 'package:nomorex/features/exercises/models/exercise.dart';
import 'package:nomorex/features/exercises/providers/exercises_provider.dart';
import 'package:nomorex/features/workouts/providers/one_rep_max_provider.dart';
import 'package:nomorex/features/workouts/utils/parsed_set.dart';
import 'package:nomorex/features/workouts/widgets/set_editor.dart';
import 'package:nomorex/shared/models/editable_set_row.dart';
import 'package:nomorex/shared/models/set_type.dart';
import '../support/sets_sheet.dart';

const _cleanAndJerk = Exercise(id: 'cj', name: 'Clean & Jerk', isPredefined: true);

class _StubExercisesNotifier extends ExercisesNotifier {
  @override
  Future<List<Exercise>> build() async => const [_cleanAndJerk];
}

EditableSetRow _abs(String id, {int reps = 8, double kg = 60, SetType type = SetType.working}) =>
    EditableSetRow(id: id, weightMode: 'absolute', targetReps: reps, absoluteWeightKg: kg, setType: type);

EditableSetRow _pct(String id, {int reps = 8, double pct = 70, String? basis}) => EditableSetRow(
      id: id,
      weightMode: 'percentage',
      targetReps: reps,
      percentage: pct,
      basisExerciseId: basis,
      basisExerciseName: basis == null ? null : _cleanAndJerk.name,
    );

void main() {
  group('addSheetPrefill', () {
    test('no sets: the sheet opens blank', () {
      expect(addSheetPrefill(const []), isNull);
    });

    test('copies the last group, whole, whatever its load', () {
      final prefill = addSheetPrefill([
        _pct('a'),
        _abs('b', reps: 8, kg: lbsToKg(145)),
        _abs('c', reps: 8, kg: lbsToKg(145)),
      ])!;
      expect(prefill.sets, 2);
      expect(prefill.reps, 8);
      expect(prefill.weightKg, closeTo(lbsToKg(145), 1e-9));
      expect(prefill.percentage, isNull);
    });

    test('a percentage group carries its %1RM range, basis, RPE and type', () {
      final prefill = addSheetPrefill([
        _abs('z'),
        EditableSetRow(
          id: 'a',
          weightMode: 'percentage',
          targetReps: 3,
          targetRepsMax: 5,
          percentage: 70,
          percentageMax: 75,
          rpeMin: 7,
          rpeMax: 8,
          basisExerciseId: 'cj',
          basisExerciseName: 'Clean & Jerk',
          setType: SetType.cooldown,
        ),
      ])!;
      expect(prefill.sets, 1);
      expect(prefill.reps, 3);
      expect(prefill.repsMax, 5);
      expect(prefill.percentage, 70);
      expect(prefill.percentageMax, 75);
      expect(prefill.rpeMin, 7);
      expect(prefill.rpeMax, 8);
      expect(prefill.basisExerciseId, 'cj');
      expect(prefill.setType, SetType.cooldown);
    });

    test('an open-load group prefills an open load', () {
      final prefill = addSheetPrefill([
        const EditableSetRow(id: 'a', weightMode: 'open', targetReps: 7, targetRepsMax: 9),
      ])!;
      expect(prefill.weightKg, isNull);
      expect(prefill.percentage, isNull);
      expect(prefill.repsMax, 9);
    });

    test('with no sets, a lift with a 1RM starts on 70% of it, and one without on a weight', () {
      final withMax = addSheetPrefill(const [], exercise: _cleanAndJerk, hasOneRepMax: true)!;
      expect(withMax.percentage, 70);
      expect(withMax.noLoad, isFalse);
      expect(addSheetPrefill(const [], exercise: _cleanAndJerk), isNull);
    });

    test('a no-load default wins over a 1RM', () {
      const run = Exercise(id: 'run', name: 'Run', isPredefined: true, defaultLoad: 'none');
      final prefill = addSheetPrefill(const [], exercise: run, hasOneRepMax: true)!;
      expect(prefill.noLoad, isTrue);
      expect(prefill.percentage, isNull);
    });
  });

  group('SetEditor add sheets open with the last batch', () {
    Future<void> pump(WidgetTester tester, SetEditor editor) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          exercisesProvider.overrideWith(() => _StubExercisesNotifier()),
          oneRepMaxProvider.overrideWith((ref) async => const {}),
          oneRepMaxByNameProvider.overrideWith((ref) async => const {}),
        ],
        child: MaterialApp(home: Scaffold(body: SingleChildScrollView(child: editor))),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('Add sets after 2 × 8 @ 145 lbs adds 2 × 8 @ 145 lbs untouched', (tester) async {
      AbsoluteSetBatch? added;
      await pump(
        tester,
        SetEditor(
          sets: [_abs('a', kg: lbsToKg(145)), _abs('b', kg: lbsToKg(145))],
          unit: 'lbs',
          currentExerciseId: 'e1',
          currentExerciseName: 'Bench Press',
          onAddPercentageSets: (_) async {},
          onAddAbsoluteSets: (batch) async => added = batch,
          onReplaceGroup: (_, _, _) async {},
          onReorderSets: (_) async {},
        ),
      );

      await openSetsSheet(tester);
      // Still an add sheet, not an edit of the group it copied.
      expect(find.text('Add sets · Bench Press'), findsOneWidget);
      expect(find.text('145'), findsOneWidget);

      await tester.tap(find.byKey(const Key('set_editor_add')));
      await tester.pumpAndSettle();
      expect(added!.sets, 2);
      expect(added!.reps, 8);
      expect(added!.weightKg, closeTo(lbsToKg(145), 0.01));
    });

    testWidgets('Add sets after 3 × 8 @ 70% of C&J adds the same', (tester) async {
      List<ParsedSet>? added;
      await pump(
        tester,
        SetEditor(
          sets: [for (final id in ['a', 'b', 'c']) _pct(id, basis: 'cj')],
          unit: 'kg',
          currentExerciseId: 'e1',
          currentExerciseName: 'Front Squat',
          onAddPercentageSets: (sets) async => added = sets,
          onAddAbsoluteSets: (_) async {},
          onReplaceGroup: (_, _, _) async {},
          onReorderSets: (_) async {},
        ),
      );

      await openSetsSheet(tester);
      expect(find.text('Add sets · Front Squat'), findsOneWidget);

      await tester.tap(find.byKey(const Key('set_editor_add')));
      await tester.pumpAndSettle();
      expect(added, hasLength(3));
      expect(added!.first.targetReps, 8);
      expect(added!.first.percentage, 70);
      expect(added!.first.basisExerciseId, 'cj');
    });
  });
}
