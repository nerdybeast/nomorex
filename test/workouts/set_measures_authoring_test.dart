import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nomorex/core/utils/distance_converter.dart';
import 'package:nomorex/features/exercises/models/exercise.dart';
import 'package:nomorex/features/exercises/models/exercise_defaults.dart';
import 'package:nomorex/features/exercises/providers/exercises_provider.dart';
import 'package:nomorex/features/profile/providers/profile_provider.dart';
import 'package:nomorex/features/workouts/providers/one_rep_max_provider.dart';
import 'package:nomorex/features/workouts/utils/parsed_set.dart';
import 'package:nomorex/features/workouts/widgets/set_editor.dart';
import 'package:nomorex/shared/models/editable_set_row.dart';
import 'package:nomorex/shared/models/one_rep_max.dart';
import 'package:nomorex/shared/models/set_measure.dart';
import '../support/sets_sheet.dart';

// Authoring sets measured by time, distance or calories (#215, stage 3
// #217): both Add sets sheets pick the measure, an optional score and, in
// the weight sheet, no load at all.

class _Exercises extends ExercisesNotifier {
  _Exercises(this.rows, [this.remembered]);
  final List<Exercise> rows;
  final List<(String, ExerciseDefaults)>? remembered;
  @override
  Future<List<Exercise>> build() async => rows;
  @override
  Future<void> setCustomDefaults(String exerciseId, ExerciseDefaults defaults) async =>
      remembered?.add((exerciseId, defaults));
}

typedef _Replace = (List<String>, int, Map<String, Object?>);

Future<void> _pump(
  WidgetTester tester, {
  List<EditableSetRow> sets = const [],
  List<Exercise> exercises = const [],
  List<(String, ExerciseDefaults)>? remembered,
  DistanceUnit distanceUnit = DistanceUnit.metric,
  DistanceUnit? exerciseDistanceUnit,
  void Function(AbsoluteSetBatch)? onAbs,
  void Function(List<ParsedSet>)? onPct,
  void Function(_Replace)? onReplace,
}) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [
      exercisesProvider.overrideWith(() => _Exercises(exercises, remembered)),
      oneRepMaxProvider.overrideWith((ref) async => const <String, OneRepMax>{}),
      oneRepMaxByNameProvider.overrideWith((ref) async => const <String, OneRepMax>{}),
      distanceUnitProvider.overrideWithValue(distanceUnit),
    ],
    child: MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: SetEditor(
            sets: sets,
            unit: 'kg',
            currentExerciseId: 'e1',
            currentExerciseName: 'Assault Bike',
            exerciseDistanceUnit: exerciseDistanceUnit,
            onAddPercentageSets: (p) async => onPct?.call(p),
            onAddAbsoluteSets: (b) async => onAbs?.call(b),
            onReplaceGroup: (ids, count, rx) async => onReplace?.call((ids, count, rx)),
            onReorderSets: (_) async {},
          ),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> _tapKey(WidgetTester tester, String key) => _tap(tester, find.byKey(Key(key)));

String _preview(WidgetTester tester) => tester
    .widget<Text>(find.descendant(of: find.byKey(const Key('set_editor_preview')), matching: find.byType(Text)).first)
    .textSpan!
    .toPlainText();

EditableSetRow _row(String id, SetMeasure measure, double amount, {SetMeasure? score, DistanceUnit? distanceUnit}) =>
    EditableSetRow(
      id: id,
      weightMode: 'none',
      measure: measure,
      targetAmount: amount,
      scoreMeasure: score,
      distanceUnit: distanceUnit,
    );

void main() {
  group('prescription columns', () {
    test('a reps set writes reps and no amount', () {
      final rx = const AbsoluteSetBatch(sets: 3, reps: 5, repsMax: 7, weightKg: 100).prescription();
      expect(rx['measure'], 'reps');
      expect((rx['target_reps'], rx['target_reps_max'], rx['target_amount']), (5, 7, null));
      expect(rx['weight_mode'], 'absolute');
    });

    test('a calories set writes its amount, no reps, and no load', () {
      final rx = const AbsoluteSetBatch(
        sets: 5,
        reps: 1,
        weightKg: null,
        noLoad: true,
        target: SetMeasureTarget(measure: SetMeasure.calories, amount: 15, score: SetMeasure.time),
      ).prescription(note: 'hard');
      expect(rx['measure'], 'calories');
      expect((rx['target_reps'], rx['target_amount'], rx['target_amount_max']), (null, 15.0, null));
      expect(rx['score_measure'], 'time');
      expect((rx['weight_mode'], rx['absolute_weight_kg']), ('none', null));
      expect(rx['note'], 'hard');
    });

    test('a distance writes the unit it was written in; any other measure writes none', () {
      const mile = SetMeasureTarget(measure: SetMeasure.distance, amount: 1609.344, distanceUnit: DistanceUnit.imperial);
      expect(targetColumns(mile, 1, null)['distance_unit'], 'imperial');
      const time = SetMeasureTarget(measure: SetMeasure.time, amount: 60, distanceUnit: DistanceUnit.imperial);
      expect(targetColumns(time, 1, null)['distance_unit'], isNull);
      expect(targetColumns(SetMeasureTarget.reps, 5, null).containsKey('distance_unit'), isTrue,
          reason: 'a group rewrite clears what the old prescription had');
    });

    test("a score that's the set's own measure is dropped", () {
      final rx = targetColumns(const SetMeasureTarget(measure: SetMeasure.time, amount: 60, score: SetMeasure.time), 1, null);
      expect(rx['score_measure'], isNull);
    });
  });

  testWidgets('calories with no load: picked, read back and added', (tester) async {
    AbsoluteSetBatch? batch;
    await _pump(tester, onAbs: (b) => batch = b);
    await openSetsSheet(tester);

    await _tapKey(tester, 'set_editor_measure_calories');
    await _tapKey(tester, 'set_editor_load_none');
    expect(find.text('Weight (kg)'), findsNothing);
    expect(_preview(tester), '1 × 10 cal');

    for (var i = 0; i < 5; i++) {
      await _tap(tester, find.bySemanticsLabel('Increase Calories'));
    }
    expect(_preview(tester), '1 × 15 cal');

    await tester.tap(find.byKey(const Key('set_editor_add')));
    await tester.pumpAndSettle();
    expect(batch!.target.measure, SetMeasure.calories);
    expect(batch!.target.amount, 15);
    expect(batch!.weightMode, 'none');
  });

  testWidgets('a distance for time, typed in yards, is stored in meters', (tester) async {
    AbsoluteSetBatch? batch;
    await _pump(tester, distanceUnit: DistanceUnit.imperial, onAbs: (b) => batch = b);
    await openSetsSheet(tester);

    await _tapKey(tester, 'set_editor_measure_distance');
    // An imperial lifter's distance switches between yards and miles.
    expect(find.bySemanticsLabel('Yards'), findsOneWidget);
    expect(find.bySemanticsLabel('Miles'), findsOneWidget);
    await _tapKey(tester, 'set_editor_score_switch');
    await _tapKey(tester, 'set_editor_load_none');
    expect(_preview(tester), '1 × 500 yd · for time');

    await tester.tap(find.byKey(const Key('set_editor_add')));
    await tester.pumpAndSettle();
    expect(batch!.target.measure, SetMeasure.distance);
    expect(batch!.target.amount, closeTo(457.2, 1e-9));
    expect(batch!.target.score, SetMeasure.time);
  });

  testWidgets('a metric lifter can write a distance in miles, and it saves as imperial', (tester) async {
    AbsoluteSetBatch? batch;
    await _pump(tester, onAbs: (b) => batch = b);
    await openSetsSheet(tester);

    await _tapKey(tester, 'set_editor_measure_distance');
    // Every unit is offered, whatever the lifter's.
    for (final unit in ['Meters', 'Kilometers', 'Yards', 'Miles']) {
      expect(find.bySemanticsLabel(unit), findsOneWidget);
    }
    await _tap(tester, find.bySemanticsLabel('Miles'));
    await tester.enterText(find.byKey(const Key('set_editor_amount')), '1');
    await tester.pumpAndSettle();
    await _tapKey(tester, 'set_editor_load_none');
    expect(_preview(tester), '1 × 1 mi');

    await tester.tap(find.byKey(const Key('set_editor_add')));
    await tester.pumpAndSettle();
    expect(batch!.target.amount, closeTo(1609.344, 1e-9));
    expect(batch!.prescription()['distance_unit'], 'imperial');
  });

  testWidgets('a time is typed as a clock and read back', (tester) async {
    AbsoluteSetBatch? batch;
    await _pump(tester, onAbs: (b) => batch = b);
    await openSetsSheet(tester);

    await _tapKey(tester, 'set_editor_measure_time');
    await _tapKey(tester, 'set_editor_load_none');
    final field = find.descendant(of: find.byKey(const Key('set_editor_amount')), matching: find.byType(TextField));
    await tester.enterText(field, '1:30');
    await tester.pump();
    expect(_preview(tester), '1 × 1:30');

    await tester.tap(find.byKey(const Key('set_editor_add')));
    await tester.pumpAndSettle();
    expect(batch!.target.amount, 90);
  });

  testWidgets('switching to the score\'s own measure drops the score', (tester) async {
    await _pump(tester);
    await openSetsSheet(tester);

    await _tapKey(tester, 'set_editor_measure_distance');
    await _tapKey(tester, 'set_editor_score_switch'); // for time
    expect(find.byKey(const Key('set_editor_score')), findsOneWidget);
    await _tapKey(tester, 'set_editor_measure_time');
    expect(find.byKey(const Key('set_editor_score')), findsNothing);
    expect(find.text('Add score'), findsOneWidget);
  });

  testWidgets('the % sheet takes a measure too: "40 m @ 50%"', (tester) async {
    List<ParsedSet>? sets;
    await _pump(tester, onPct: (p) => sets = p);
    await openSetsSheet(tester, load: 'percentage');

    await _tapKey(tester, 'set_editor_measure_distance');
    expect(_preview(tester), startsWith('1 × 500 m @ 70%'));
    await tester.tap(find.byKey(const Key('set_editor_add')));
    await tester.pumpAndSettle();
    final rx = sets!.single.prescription();
    expect((rx['measure'], rx['target_amount'], rx['target_reps'], rx['weight_mode']), ('distance', 500.0, null, 'percentage'));
  });

  testWidgets("a blank sheet starts from the exercise's catalog defaults", (tester) async {
    await _pump(tester, exercises: const [
      Exercise(id: 'e1', name: 'Assault Bike', isPredefined: true, defaultMeasure: SetMeasure.calories, defaultLoad: 'none'),
    ]);
    await openSetsSheet(tester);

    expect(_preview(tester), '1 × 10 cal');
    expect(find.text('Weight (kg)'), findsNothing);
  });

  group('catalog defaults (#219)', () {
    // As supabase/catalog/official_exercises.sql sets them.
    const assaultBike = Exercise(id: 'e1', name: 'Assault Bike', isPredefined: true,
        defaultMeasure: SetMeasure.calories, defaultLoad: 'none');
    const rowErg = Exercise(id: 'e1', name: 'Row Erg', isPredefined: true, defaultMeasure: SetMeasure.distance,
        defaultScoreMeasure: SetMeasure.time, defaultLoad: 'none', distanceUnit: DistanceUnit.metric);
    const plank = Exercise(id: 'e1', name: 'Plank', isPredefined: true, defaultMeasure: SetMeasure.time, defaultLoad: 'none');
    const carry = Exercise(id: 'e1', name: 'Farmer Carry', isPredefined: true,
        defaultMeasure: SetMeasure.distance, defaultLoad: 'weighted');

    testWidgets('Assault Bike opens on calories with no load', (tester) async {
      await _pump(tester, exercises: const [assaultBike]);
      await openSetsSheet(tester);
      expect(_preview(tester), '1 × 10 cal');
      expect(find.text('Weight (kg)'), findsNothing);
    });

    testWidgets('Row Erg opens on meters for time, and stays in meters for an imperial lifter', (tester) async {
      AbsoluteSetBatch? batch;
      // The screens pass the exercise's own unit, as they read it with the workout.
      await _pump(tester,
          exercises: const [rowErg],
          distanceUnit: DistanceUnit.imperial,
          exerciseDistanceUnit: rowErg.distanceUnit,
          onAbs: (b) => batch = b);
      await openSetsSheet(tester);
      expect(_preview(tester), '1 × 500 m · for time');
      expect(find.text('Weight (kg)'), findsNothing);
      await tester.tap(find.byKey(const Key('set_editor_add')));
      await tester.pumpAndSettle();
      expect((batch!.target.measure, batch!.target.amount, batch!.target.score), (SetMeasure.distance, 500.0, SetMeasure.time));
    });

    testWidgets('Plank opens on time with no load', (tester) async {
      await _pump(tester, exercises: const [plank]);
      await openSetsSheet(tester);
      expect(find.byKey(const Key('set_editor_amount')), findsOneWidget);
      expect(_preview(tester), isNot(contains('reps')));
      expect(find.text('Weight (kg)'), findsNothing);
    });

    testWidgets('a carry opens on distance and keeps its load', (tester) async {
      await _pump(tester, exercises: const [carry]);
      await openSetsSheet(tester);
      expect(_preview(tester), startsWith('1 × 500 m @'));
      expect(find.text('Weight (kg)'), findsOneWidget);
    });

    testWidgets("an official exercise never offers to remember the lifter's choice", (tester) async {
      await _pump(tester, exercises: const [assaultBike]);
      await openSetsSheet(tester);
      await _tapKey(tester, 'set_editor_measure_time');
      expect(find.byKey(const Key('set_editor_remember_defaults')), findsNothing);
    });
  });

  group("a custom exercise's defaults", () {
    const mine = Exercise(id: 'e1', name: 'Hill Sprint', isPredefined: false, userId: 'u1');

    testWidgets('are offered once the choice differs, and saved only when switched on', (tester) async {
      final remembered = <(String, ExerciseDefaults)>[];
      AbsoluteSetBatch? batch;
      await _pump(tester, exercises: const [mine], remembered: remembered, onAbs: (b) => batch = b);
      await openSetsSheet(tester);
      expect(find.byKey(const Key('set_editor_remember_defaults')), findsNothing, reason: 'reps × weight is the default');

      await _tapKey(tester, 'set_editor_measure_distance');
      await _tapKey(tester, 'set_editor_score_switch');
      await _tapKey(tester, 'set_editor_load_none');
      await tester.ensureVisible(find.byKey(const Key('set_editor_remember_defaults')));
      await tester.pumpAndSettle();
      expect(find.text('Start Assault Bike sets like this'), findsOneWidget);
      expect(find.text('Distance for time · no load'), findsOneWidget);
      await _tapKey(tester, 'set_editor_remember_defaults');

      await tester.tap(find.byKey(const Key('set_editor_add')));
      await tester.pumpAndSettle();
      expect(batch, isNotNull);
      expect(remembered.single, ('e1', const ExerciseDefaults(measure: SetMeasure.distance, score: SetMeasure.time, load: 'none')));
    });

    testWidgets('left off, nothing is saved', (tester) async {
      final remembered = <(String, ExerciseDefaults)>[];
      await _pump(tester, exercises: const [mine], remembered: remembered);
      await openSetsSheet(tester);
      await _tapKey(tester, 'set_editor_measure_calories');
      expect(find.byKey(const Key('set_editor_remember_defaults')), findsOneWidget);
      await tester.tap(find.byKey(const Key('set_editor_add')));
      await tester.pumpAndSettle();
      expect(remembered, isEmpty);
    });

    testWidgets('going back to reps × weight on one that has defaults offers to clear them', (tester) async {
      final remembered = <(String, ExerciseDefaults)>[];
      await _pump(tester, remembered: remembered, exercises: const [
        Exercise(id: 'e1', name: 'Hill Sprint', isPredefined: false, defaultMeasure: SetMeasure.time, defaultLoad: 'none'),
      ]);
      await openSetsSheet(tester);
      expect(find.byKey(const Key('set_editor_remember_defaults')), findsNothing, reason: 'it opened on its defaults');
      await _tapKey(tester, 'set_editor_measure_reps');
      await _tapKey(tester, 'set_editor_load_weight');
      expect(find.text('Reps × weight'), findsOneWidget);
      await _tapKey(tester, 'set_editor_remember_defaults');
      await tester.tap(find.byKey(const Key('set_editor_add')));
      await tester.pumpAndSettle();
      expect(remembered.single.$2, ExerciseDefaults.none);
    });
  });

  group('editing a group', () {
    testWidgets('a calories group reopens as calories and saves as one', (tester) async {
      final replaced = <_Replace>[];
      await _pump(
        tester,
        sets: [for (var i = 0; i < 3; i++) _row('s$i', SetMeasure.calories, 15, score: SetMeasure.time)],
        onReplace: replaced.add,
      );
      expect(find.text('3 × 15 cal'), findsOneWidget);

      await _tapKey(tester, 'set_group_s0');
      expect(find.text('Save 3 sets'), findsOneWidget);
      expect(_preview(tester), '3 × 15 cal · for time');
      expect(find.text('Weight (kg)'), findsNothing);

      await tester.tap(find.byKey(const Key('set_editor_add')));
      await tester.pumpAndSettle();
      final (ids, count, rx) = replaced.single;
      expect(ids, ['s0', 's1', 's2']);
      expect(count, 3);
      expect((rx['measure'], rx['target_amount'], rx['target_reps']), ('calories', 15.0, null));
      expect((rx['score_measure'], rx['weight_mode']), ('time', 'none'));
    });

    testWidgets('Undo brings a removed calories group back as calories with no load', (tester) async {
      AbsoluteSetBatch? batch;
      await _pump(
        tester,
        sets: [_row('s0', SetMeasure.calories, 15, score: SetMeasure.time)],
        onAbs: (b) => batch = b,
      );
      await _tapKey(tester, 'set_group_more_s0');
      await _tap(tester, find.text('Remove set'));
      expect(find.text('Removed 1 × 15 cal'), findsOneWidget);

      await _tap(tester, find.text('Undo'));
      final rx = batch!.prescription();
      expect((rx['measure'], rx['target_amount'], rx['score_measure'], rx['weight_mode']), ('calories', 15.0, 'time', 'none'));
    });

    testWidgets('an untouched distance keeps its exact meters in yards', (tester) async {
      final replaced = <_Replace>[];
      await _pump(
        tester,
        distanceUnit: DistanceUnit.imperial,
        sets: [for (var i = 0; i < 2; i++) _row('s$i', SetMeasure.distance, 500)],
        onReplace: replaced.add,
      );
      await _tapKey(tester, 'set_group_s0');
      expect(_preview(tester), '2 × 547 yd');

      await tester.tap(find.byKey(const Key('set_editor_add')));
      await tester.pumpAndSettle();
      expect(replaced.single.$3['target_amount'], 500);
    });

    testWidgets('a mile set reads and reopens in miles for a metric lifter, apart from the same meters', (tester) async {
      final replaced = <_Replace>[];
      await _pump(
        tester,
        sets: [
          _row('mi', SetMeasure.distance, 1609.344, distanceUnit: DistanceUnit.imperial),
          _row('km', SetMeasure.distance, 1609.344),
        ],
        onReplace: replaced.add,
      );
      // The same meters, written in different units, are two groups.
      expect(find.text('1 × 1 mi'), findsOneWidget);
      expect(find.text('1 × 1.61 km'), findsOneWidget);

      await _tapKey(tester, 'set_group_mi');
      expect(_preview(tester), '1 × 1 mi');
      await tester.tap(find.byKey(const Key('set_editor_add')));
      await tester.pumpAndSettle();
      expect(replaced.single.$3['distance_unit'], 'imperial');
      expect(replaced.single.$3['target_amount'], 1609.344);
    });

    testWidgets('switching a long distance to km keeps it, and back', (tester) async {
      final replaced = <_Replace>[];
      await _pump(
        tester,
        sets: [_row('s0', SetMeasure.distance, 2000)],
        onReplace: replaced.add,
      );
      await _tapKey(tester, 'set_group_s0');
      // The unit toggle opens on km, the unit the distance reads best in;
      // switching changes what's typed, never the distance.
      expect(find.text('2'), findsOneWidget);
      await _tap(tester, find.bySemanticsLabel('Meters'));
      expect(find.text('2000'), findsOneWidget);
      expect(_preview(tester), '1 × 2 km');
      await _tap(tester, find.bySemanticsLabel('Kilometers'));
      expect(find.text('2'), findsOneWidget);

      await tester.tap(find.byKey(const Key('set_editor_add')));
      await tester.pumpAndSettle();
      expect(replaced.single.$3['target_amount'], 2000);
    });
  });
}
