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
      expect(addSheetPrefill(const [], percentage: false), isNull);
      expect(addSheetPrefill(const [], percentage: true), isNull);
    });

    test('copies the last group of the same kind, whole', () {
      final prefill = addSheetPrefill([
        _abs('a', reps: 5, kg: 100),
        _abs('b', reps: 8, kg: lbsToKg(145)),
        _abs('c', reps: 8, kg: lbsToKg(145)),
        _pct('d'),
      ], percentage: false)!;
      expect(prefill.sets, 2);
      expect(prefill.reps, 8);
      expect(prefill.weightKg, closeTo(lbsToKg(145), 1e-9));
    });

    test('a percentage group carries its %1RM range, basis, RPE and type', () {
      final prefill = addSheetPrefill([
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
      ], percentage: true)!;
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
      ], percentage: false)!;
      expect(prefill.weightKg, isNull);
      expect(prefill.repsMax, 9);
    });

    test('with none of its kind, the other kind lends count, reps and type but no load', () {
      final forWeight = addSheetPrefill([_pct('a', reps: 6, pct: 80, basis: 'cj'), _pct('b', reps: 6, pct: 80, basis: 'cj')],
          percentage: false)!;
      expect(forWeight.sets, 2);
      expect(forWeight.reps, 6);
      // 0, not null: null would switch on "No set load".
      expect(forWeight.weightKg, 0);

      final forPct = addSheetPrefill([_abs('a', type: SetType.warmup)], percentage: true)!;
      expect(forPct.reps, 8);
      expect(forPct.setType, SetType.warmup);
      expect(forPct.percentage, isNull);
      expect(forPct.basisExerciseId, isNull);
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

    testWidgets('Add sets (weight) after 2 × 8 @ 145 lbs adds 2 × 8 @ 145 lbs untouched', (tester) async {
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

      await tester.tap(find.text('Add sets (weight)'));
      await tester.pumpAndSettle();
      // Still an add sheet, not an edit of the group it copied.
      expect(find.text('Add sets · Bench Press'), findsOneWidget);
      expect(find.text('145'), findsOneWidget);

      await tester.tap(find.byKey(const Key('set_editor_add')));
      await tester.pumpAndSettle();
      expect(added!.sets, 2);
      expect(added!.reps, 8);
      expect(added!.weightKg, closeTo(lbsToKg(145), 0.01));
    });

    testWidgets('Add sets (%) after 3 × 8 @ 70% of C&J adds the same', (tester) async {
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

      await tester.tap(find.text('Add sets (%)'));
      await tester.pumpAndSettle();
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
