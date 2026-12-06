import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nomorex/core/utils/distance_converter.dart';
import 'package:nomorex/features/profile/providers/profile_provider.dart';
import 'package:nomorex/features/programs/models/program_exercise.dart';
import 'package:nomorex/features/programs/models/program_set.dart';
import 'package:nomorex/features/programs/utils/program_day_brief.dart';
import 'package:nomorex/features/programs/utils/program_edit_summary.dart';
import 'package:nomorex/features/workouts/models/workout.dart';
import 'package:nomorex/features/workouts/models/workout_exercise.dart';
import 'package:nomorex/features/workouts/models/workout_set.dart';
import 'package:nomorex/features/workouts/utils/set_target.dart';
import 'package:nomorex/features/workouts/widgets/live_set_row.dart';
import 'package:nomorex/features/workouts/widgets/workout_summary.dart';
import 'package:nomorex/shared/models/editable_set_row.dart';
import 'package:nomorex/shared/models/set_measure.dart';
import 'package:nomorex/shared/widgets/duration_stepper_field.dart';
import 'package:nomorex/shared/widgets/set_pr_link.dart';

// Sets measured by time, distance or calories (#215, stage 2 #216): read and
// shown everywhere a set is, in the lifter's distance unit unless the
// exercise pins its own.

WorkoutSet _set({
  String id = 's1',
  SetMeasure measure = SetMeasure.reps,
  int? targetReps,
  double? amount,
  double? amountMax,
  SetMeasure? score,
  String weightMode = 'none',
  double? kg,
  SetStatus status = SetStatus.pending,
  double? actualDistanceM,
  double? actualDurationS,
  DistanceUnit? distanceUnit,
}) =>
    WorkoutSet(
      id: id,
      workoutExerciseId: 'we1',
      position: 0,
      weightMode: weightMode,
      measure: measure,
      targetReps: targetReps,
      targetAmount: amount,
      targetAmountMax: amountMax,
      scoreMeasure: score,
      distanceUnit: distanceUnit,
      absoluteWeightKg: kg,
      status: status,
      actualDistanceM: actualDistanceM,
      actualDurationS: actualDurationS,
    );

EditableSetRow _row(SetMeasure measure, {double? amount, int? reps, String weightMode = 'none', double? kg, SetMeasure? score}) =>
    EditableSetRow(
      id: 'r',
      weightMode: weightMode,
      measure: measure,
      targetAmount: amount,
      targetReps: reps,
      absoluteWeightKg: kg,
      scoreMeasure: score,
    );

Future<String> _main(WidgetTester tester, WorkoutSet set,
    {DistanceUnit lifter = DistanceUnit.metric, DistanceUnit? exercise}) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [distanceUnitProvider.overrideWithValue(lifter)],
    child: MaterialApp(
      home: Scaffold(
        body: SetPrescriptionLines(
          set: set,
          oneRepMax: null,
          basisExerciseId: 'ex1',
          basisExerciseName: 'Row',
          unit: 'kg',
          exerciseDistanceUnit: exercise,
        ),
      ),
    ),
  ));
  return tester.widget<Text>(find.byKey(ValueKey('set_main_${set.id}'))).textSpan!.toPlainText();
}

String? _detail(WidgetTester tester, String id) {
  final f = find.byKey(ValueKey('set_detail_$id'));
  return f.evaluate().isEmpty ? null : tester.widget<Text>(f).textSpan!.toPlainText();
}

void main() {
  group('SetMeasure', () {
    test('reads each stored measure, and anything unknown as reps', () {
      expect(SetMeasure.fromDb('calories'), SetMeasure.calories);
      expect(SetMeasure.fromDb('distance'), SetMeasure.distance);
      expect(SetMeasure.fromDb(null), SetMeasure.reps);
      expect(SetMeasure.fromDb('watts'), SetMeasure.reps);
    });

    test('a score reads as none when absent or unknown', () {
      expect(SetMeasure.tryFromDb('time'), SetMeasure.time);
      expect(SetMeasure.tryFromDb(null), isNull);
      expect(SetMeasure.tryFromDb('watts'), isNull);
    });
  });

  group('models', () {
    test('a workout set reads its measure, amount, score and logged results', () {
      final s = WorkoutSet.fromJson({
        'id': 's',
        'workout_exercise_id': 'we',
        'position': 0,
        'weight_mode': 'none',
        'measure': 'distance',
        'target_amount': 500,
        'target_amount_max': 600,
        'score_measure': 'time',
        'actual_duration_s': 102,
        'actual_distance_m': 500,
        'actual_calories': null,
      });
      expect(s.measure, SetMeasure.distance);
      expect(s.targetAmount, 500);
      expect(s.targetAmountMax, 600);
      expect(s.scoreMeasure, SetMeasure.time);
      expect(s.actualDurationS, 102);
      expect(s.actualDistanceM, 500);
      final row = s.toEditableRow();
      expect((row.measure, row.targetAmount, row.targetAmountMax, row.scoreMeasure),
          (SetMeasure.distance, 500.0, 600.0, SetMeasure.time));
    });

    test('a set reads the distance unit it was written in, and carries it into the editor', () {
      final w = WorkoutSet.fromJson({
        'id': 's',
        'workout_exercise_id': 'we',
        'position': 0,
        'weight_mode': 'none',
        'measure': 'distance',
        'target_amount': 1609.344,
        'distance_unit': 'imperial',
      });
      expect(w.distanceUnit, DistanceUnit.imperial);
      expect(w.toEditableRow().distanceUnit, DistanceUnit.imperial);
      final p = ProgramSet.fromJson({
        'id': 's',
        'program_exercise_id': 'pe',
        'position': 0,
        'weight_mode': 'none',
        'measure': 'distance',
        'target_amount': 600,
        'distance_unit': 'metric',
      });
      expect(p.toEditableRow().distanceUnit, DistanceUnit.metric);
      final before = ProgramSet.fromJson({'id': 's', 'program_exercise_id': 'pe', 'position': 0, 'weight_mode': 'none'});
      expect(before.distanceUnit, isNull, reason: 'a set from before follows the exercise, then the lifter');
    });

    test('a set from before measures reads as reps', () {
      final s = ProgramSet.fromJson({'id': 's', 'program_exercise_id': 'pe', 'position': 0, 'weight_mode': 'absolute'});
      expect(s.measure, SetMeasure.reps);
      expect(s.targetAmount, isNull);
      expect(s.scoreMeasure, isNull);
    });

    test("an exercise reads the distance unit its catalog row pins", () {
      final pinned = WorkoutExercise.fromJson({
        'id': 'we',
        'workout_id': 'w',
        'exercise_id': 'e',
        'position': 0,
        'exercises': {'name': 'Row Erg', 'distance_unit': 'metric'},
      });
      expect(pinned.distanceUnit, DistanceUnit.metric);
      final free = ProgramExercise.fromJson({
        'id': 'pe',
        'program_day_id': 'd',
        'exercise_id': 'e',
        'position': 0,
        'exercises': {'name': 'Run'},
      });
      expect(free.distanceUnit, isNull);
    });
  });

  group('setTarget', () {
    String t(SetMeasure m, {int? reps, int? repsMax, double? a, double? b, DistanceUnit u = DistanceUnit.metric}) =>
        setTarget(measure: m, targetReps: reps, targetRepsMax: repsMax, targetAmount: a, targetAmountMax: b, distanceUnit: u);

    test('reps', () => expect(t(SetMeasure.reps, reps: 8, repsMax: 12), '8–12'));
    test('calories', () => expect(t(SetMeasure.calories, a: 12, b: 15), '12–15 cal'));
    test('time', () => expect(t(SetMeasure.time, a: 60), '1:00'));
    test('distance in either unit', () {
      expect(t(SetMeasure.distance, a: 500), '500 m');
      expect(t(SetMeasure.distance, a: 500, u: DistanceUnit.imperial), '547 yd');
    });
  });

  group('summaries', () {
    test('setsLine: count by amount, no load for a no-load set, and the score', () {
      expect(setsLine('Assault Bike', [for (var i = 0; i < 5; i++) _row(SetMeasure.calories, amount: 15)], 'kg'), '5 × 15 cal');
      expect(
        setsLine('Row', [for (var i = 0; i < 4; i++) _row(SetMeasure.distance, amount: 500, score: SetMeasure.time)], 'kg'),
        '4 × 500 m · for time',
      );
      expect(
        setsLine('Farmer Carry', [for (var i = 0; i < 3; i++) _row(SetMeasure.distance, amount: 40, weightMode: 'absolute', kg: 32)], 'kg',
            distanceUnit: DistanceUnit.imperial),
        '3 × 44 yd · 32 kg',
      );
    });

    test('sets that ask for different measures are counted, not described', () {
      expect(setsLine('Mixed', [_row(SetMeasure.calories, amount: 15), _row(SetMeasure.reps, reps: 15)], 'kg'), '2 sets');
    });

    test("exerciseLine uses the exercise's own unit over the lifter's", () {
      final erg = ProgramExercise(
        id: 'pe',
        programDayId: 'd',
        exerciseId: 'e',
        exerciseName: 'Row Erg',
        position: 0,
        distanceUnit: DistanceUnit.metric,
        sets: [
          for (var i = 0; i < 2; i++)
            ProgramSet(
              id: 'p$i',
              programExerciseId: 'pe',
              position: i,
              weightMode: 'none',
              measure: SetMeasure.distance,
              targetAmount: 2000,
            ),
        ],
      );
      expect(exerciseLine(erg, 'lbs', distanceUnit: DistanceUnit.imperial), '2 × 2 km');
    });

    test('a group label counts by what each set asks for', () {
      final group = groupConsecutiveSets([
        for (var i = 0; i < 3; i++)
          ProgramSet(id: 'p$i', programExerciseId: 'pe', position: i, weightMode: 'none', measure: SetMeasure.calories, targetAmount: 15),
      ]).single;
      expect(setGroupLabel(group), '3 × 15 cal');
    });

    test('a group written in miles is labelled in miles, apart from the same meters', () {
      ProgramSet p(String id, DistanceUnit? u) => ProgramSet(
          id: id, programExerciseId: 'pe', position: 0, weightMode: 'none', measure: SetMeasure.distance,
          targetAmount: 1609.344, distanceUnit: u);
      final groups = groupConsecutiveSets([p('a', DistanceUnit.imperial), p('b', null)]);
      expect([for (final g in groups) setGroupLabel(g)], ['1 × 1 mi', '1 × 1.61 km']);
    });

    test('sets that differ only in measure or amount stay in separate groups', () {
      ProgramSet p(String id, SetMeasure m, double? a, {int? reps}) => ProgramSet(
            id: id, programExerciseId: 'pe', position: 0, weightMode: 'none', measure: m, targetAmount: a, targetReps: reps);
      final groups = groupConsecutiveSets([
        p('a', SetMeasure.calories, 15),
        p('b', SetMeasure.calories, 12),
        p('c', SetMeasure.reps, null, reps: 15),
      ]);
      expect(groups.length, 3);
    });
  });

  group('SetPrescriptionLines', () {
    testWidgets('a no-load calories set is just its target', (tester) async {
      expect(await _main(tester, _set(measure: SetMeasure.calories, amount: 15)), '15 cal');
      expect(_detail(tester, 's1'), isNull);
      expect(find.byType(SetPrLink), findsNothing);
      expect(find.textContaining('choose load'), findsNothing);
    });

    testWidgets('a distance set with a load reads "40 m @ 32 kg"', (tester) async {
      expect(await _main(tester, _set(measure: SetMeasure.distance, amount: 40, weightMode: 'absolute', kg: 32)), '40 m @ 32 kg');
    });

    testWidgets('a score leads the second line', (tester) async {
      expect(
        await _main(tester, _set(measure: SetMeasure.distance, amount: 500, amountMax: 600, score: SetMeasure.time)),
        '500–600 m',
      );
      expect(_detail(tester, 's1'), 'for time');
    });

    testWidgets("distances follow the lifter's unit unless the exercise pins one", (tester) async {
      expect(await _main(tester, _set(measure: SetMeasure.distance, amount: 500), lifter: DistanceUnit.imperial), '547 yd');
      expect(
        await _main(tester, _set(measure: SetMeasure.distance, amount: 500),
            lifter: DistanceUnit.imperial, exercise: DistanceUnit.metric),
        '500 m',
      );
    });

    testWidgets('a set written in miles reads in miles, over the lifter and the exercise', (tester) async {
      final mile = _set(measure: SetMeasure.distance, amount: 1609.344, distanceUnit: DistanceUnit.imperial);
      expect(await _main(tester, mile), '1 mi');
      expect(await _main(tester, mile, exercise: DistanceUnit.metric), '1 mi');
    });

    testWidgets('a reps set with no load reads its reps', (tester) async {
      expect(await _main(tester, _set(targetReps: 50, score: SetMeasure.time)), '50 reps');
      expect(_detail(tester, 's1'), 'for time');
    });

    testWidgets('a reps set with a load still reads "reps × load"', (tester) async {
      expect(await _main(tester, _set(targetReps: 5, weightMode: 'absolute', kg: 100)), '5 × 100 kg');
    });
  });

  testWidgets("the session summary shows a distance set's distance and its recorded time", (tester) async {
    final workout = Workout(
      id: 'w',
      userId: 'u',
      title: 'Row day',
      date: DateTime(2026, 12, 5),
      updatedAt: DateTime(2026, 12, 5),
      workoutGroupId: 'w',
      status: 'finished',
      exercises: [
        WorkoutExercise(
          id: 'we1',
          workoutId: 'w',
          exerciseId: 'e',
          exerciseName: 'Row Erg',
          position: 0,
          distanceUnit: DistanceUnit.metric,
          sets: [
            _set(
              measure: SetMeasure.distance,
              amount: 500,
              score: SetMeasure.time,
              status: SetStatus.done,
              actualDistanceM: 500,
              actualDurationS: 102,
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [distanceUnitProvider.overrideWithValue(DistanceUnit.imperial)],
      child: MaterialApp(home: Scaffold(body: SingleChildScrollView(child: WorkoutSummary(workout: workout, unit: 'kg', readOnly: true)))),
    ));
    expect(find.text('500 m · 1:42'), findsOneWidget);
    expect(find.textContaining('rep'), findsNothing);
  });

  testWidgets('the time field reads and steps a clock time', (tester) async {
    var seconds = 60.0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => DurationStepperField(
            label: 'Time',
            seconds: seconds,
            onChanged: (v) => setState(() => seconds = v),
          ),
        ),
      ),
    ));
    expect(find.text('1:00'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Increase Time'));
    await tester.pump();
    expect(seconds, 75);
    expect(find.text('1:15'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '2:30');
    await tester.pump();
    expect(seconds, 150);

    // A half-typed time is left alone until it reads as one.
    await tester.enterText(find.byType(TextField), '3:');
    await tester.pump();
    expect(seconds, 150);
  });
}
