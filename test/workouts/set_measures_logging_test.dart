import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nomorex/core/utils/distance_converter.dart';
import 'package:nomorex/features/exercises/models/exercise.dart';
import 'package:nomorex/features/exercises/providers/exercises_provider.dart';
import 'package:nomorex/features/profile/providers/profile_provider.dart';
import 'package:nomorex/features/workouts/models/workout.dart';
import 'package:nomorex/features/workouts/models/workout_exercise.dart';
import 'package:nomorex/features/workouts/models/workout_set.dart';
import 'package:nomorex/features/workouts/providers/finished_workouts_provider.dart';
import 'package:nomorex/features/workouts/providers/one_rep_max_provider.dart';
import 'package:nomorex/features/workouts/providers/workout_detail_provider.dart';
import 'package:nomorex/features/workouts/screens/workout_detail_screen.dart';
import 'package:nomorex/features/workouts/utils/set_result.dart';
import 'package:nomorex/features/workouts/widgets/live_set_row.dart';
import 'package:nomorex/features/workouts/widgets/workout_summary.dart';
import 'package:nomorex/shared/models/set_measure.dart';

// Logging, finishing and history for sets measured by time, distance or
// calories (#215, stage 4 #218).

typedef _Saved = ({int? reps, double? weightKg, double? durationS, double? distanceM, double? calories});

class _Detail extends WorkoutDetailNotifier {
  _Detail(this._workout, this.saved);
  final Workout _workout;
  final List<_Saved> saved;
  @override
  Future<Workout> build(String workoutId) async => _workout;
  @override
  Future<void> logSet(
    String setId, {
    required int? reps,
    required double? rpe,
    required double? weightKg,
    double? durationS,
    double? distanceM,
    double? calories,
  }) async =>
      saved.add((reps: reps, weightKg: weightKg, durationS: durationS, distanceM: distanceM, calories: calories));
}

class _NoExercises extends ExercisesNotifier {
  @override
  Future<List<Exercise>> build() async => const [];
}

class _NoHistory extends FinishedWorkoutsNotifier {
  @override
  Future<List<Workout>> build() async => const [];
}

WorkoutSet _set({
  String id = 's1',
  SetMeasure measure = SetMeasure.calories,
  double amount = 15,
  double? amountMax,
  SetMeasure? score,
  String weightMode = 'none',
  double? kg,
  int? targetReps,
  SetStatus status = SetStatus.pending,
  bool logged = true,
  int? actualReps,
  double? actualWeightKg,
  double? actualDurationS,
  double? actualDistanceM,
  double? actualCalories,
  DistanceUnit? distanceUnit,
}) =>
    WorkoutSet(
      id: id,
      workoutExerciseId: 'we1',
      position: 0,
      weightMode: weightMode,
      absoluteWeightKg: kg,
      measure: measure,
      targetReps: measure.isReps ? (targetReps ?? 5) : null,
      targetAmount: measure.isReps ? null : amount,
      targetAmountMax: amountMax,
      scoreMeasure: score,
      distanceUnit: distanceUnit,
      status: status,
      loggedAt: status != SetStatus.pending && logged ? DateTime(2026, 12, 5, 9, 10) : null,
      actualReps: actualReps,
      actualWeightKg: actualWeightKg,
      actualDurationS: actualDurationS,
      actualDistanceM: actualDistanceM,
      actualCalories: actualCalories,
    );

Workout _workout(List<WorkoutSet> sets, {String status = 'in_progress', DistanceUnit? pinned, String name = 'Row Erg'}) =>
    Workout(
      id: 'w1',
      userId: 'u1',
      title: 'Conditioning',
      date: DateTime(2026, 12, 5),
      updatedAt: DateTime(2026, 12, 5),
      workoutGroupId: 'g1',
      status: status,
      startedAt: DateTime(2026, 12, 5, 9),
      finishedAt: status == 'finished' ? DateTime(2026, 12, 5, 10) : null,
      exercises: [
        WorkoutExercise(
          id: 'we1',
          workoutId: 'w1',
          exerciseId: 'e1',
          exerciseName: name,
          position: 0,
          distanceUnit: pinned,
          sets: sets,
        ),
      ],
    );

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
}

/// The live workout screen with [set], its log sheet open.
Future<List<_Saved>> _openLog(
  WidgetTester tester,
  WorkoutSet set, {
  DistanceUnit distanceUnit = DistanceUnit.metric,
}) async {
  final saved = <_Saved>[];
  await tester.pumpWidget(ProviderScope(
    overrides: [
      workoutDetailProvider('w1').overrideWith(() => _Detail(_workout([set]), saved)),
      oneRepMaxProvider.overrideWith((ref) async => const {}),
      oneRepMaxByNameProvider.overrideWith((ref) async => const {}),
      exercisesProvider.overrideWith(() => _NoExercises()),
      finishedWorkoutsProvider.overrideWith(() => _NoHistory()),
      unitPreferenceProvider.overrideWithValue('kg'),
      distanceUnitProvider.overrideWithValue(distanceUnit),
    ],
    child: const MaterialApp(home: WorkoutDetailScreen(workoutId: 'w1')),
  ));
  await _settle(tester);
  final chip = find.byKey(ValueKey('set_log_${set.id}'));
  await tester.ensureVisible(chip);
  await tester.tap(chip);
  await _settle(tester);
  return saved;
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await _settle(tester);
  await tester.tap(f);
  await _settle(tester);
}

Future<void> _type(WidgetTester tester, String key, String text) async {
  final field = find.descendant(of: find.byKey(Key(key)), matching: find.byType(TextField));
  await tester.ensureVisible(field);
  await tester.enterText(field, text);
  await tester.pump();
}

String _prescribed(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const Key('log_set_prescribed'))).textSpan!.toPlainText();

void main() {
  group('the log chip', () {
    String? chip(WorkoutSet s, {DistanceUnit u = DistanceUnit.metric}) => loggedSummary(s, 'kg', s.absoluteWeightKg, distanceUnit: u);

    test('a set done as prescribed reads "Done"', () {
      expect(chip(_set(status: SetStatus.done, actualCalories: 15)), isNull);
      expect(chip(_set(status: SetStatus.done, logged: false)), isNull);
    });

    test('a different amount reads as what was done', () {
      expect(chip(_set(status: SetStatus.done, actualCalories: 18)), '18 cal');
      // Within a range counts as prescribed.
      expect(chip(_set(status: SetStatus.done, amount: 12, amountMax: 15, actualCalories: 14)), isNull);
    });

    test('a score is read after the amount', () {
      final s = _set(measure: SetMeasure.distance, amount: 500, score: SetMeasure.time, status: SetStatus.done, actualDistanceM: 500, actualDurationS: 102);
      expect(chip(s), '500 m · 1:42');
      expect(chip(s, u: DistanceUnit.imperial), '547 yd · 1:42');
    });

    test('anything else recorded is read too', () {
      final s = _set(measure: SetMeasure.time, amount: 60, status: SetStatus.done, actualDurationS: 60, actualCalories: 21);
      expect(chip(s), '1:00 · 21 cal');
    });

    test('a carry at a different weight reads "40 m @ 36 kg"', () {
      final s = _set(
        measure: SetMeasure.distance,
        amount: 40,
        weightMode: 'absolute',
        kg: 32,
        status: SetStatus.done,
        actualDistanceM: 40,
        actualWeightKg: 36,
      );
      expect(chip(s), '40 m @ 36 kg');
    });
  });

  group('the log sheet', () {
    testWidgets('a calories set: no weight, starts at the target, saves calories', (tester) async {
      final saved = await _openLog(tester, _set());

      expect(_prescribed(tester), 'Prescribed  15 cal');
      expect(find.byKey(const Key('log_set_add_weight')), findsNothing);
      expect(find.byKey(const Key('log_set_reps')), findsNothing);
      expect(find.byKey(const Key('log_set_calories')), findsOneWidget);

      await _tap(tester, find.byKey(const Key('log_set_save')));
      expect(saved.single, (reps: null, weightKg: null, durationS: null, distanceM: null, calories: 15.0));
    });

    testWidgets('a distance for time shows the time from the start and saves both', (tester) async {
      final saved = await _openLog(tester, _set(measure: SetMeasure.distance, amount: 500, score: SetMeasure.time));

      expect(_prescribed(tester), 'Prescribed  500 m · for time');
      expect(find.byKey(const Key('log_set_time')), findsOneWidget);
      await _type(tester, 'log_set_time', '1:42');

      await _tap(tester, find.byKey(const Key('log_set_save')));
      expect(saved.single.distanceM, 500);
      expect(saved.single.durationS, 102);
    });

    testWidgets('a score left at zero is saved as not recorded', (tester) async {
      final saved = await _openLog(tester, _set(measure: SetMeasure.distance, amount: 500, score: SetMeasure.time));
      await _tap(tester, find.byKey(const Key('log_set_save')));
      expect(saved.single.durationS, isNull);
      expect(saved.single.distanceM, 500);
    });

    testWidgets('an untouched distance keeps its exact meters in yards', (tester) async {
      final saved = await _openLog(
        tester,
        _set(measure: SetMeasure.distance, amount: 500),
        distanceUnit: DistanceUnit.imperial,
      );
      expect(find.byTooltip('Switch to mi'), findsOneWidget);
      await _tap(tester, find.byKey(const Key('log_set_save')));
      expect(saved.single.distanceM, 500);
    });

    testWidgets('a changed distance is converted from what was typed', (tester) async {
      final saved = await _openLog(
        tester,
        _set(measure: SetMeasure.distance, amount: 500),
        distanceUnit: DistanceUnit.imperial,
      );
      await _type(tester, 'log_set_distance', '600');
      await _tap(tester, find.byKey(const Key('log_set_save')));
      expect(saved.single.distanceM, closeTo(548.64, 1e-9));
    });

    testWidgets('"Add calories" records another measure; removing it drops it', (tester) async {
      final saved = await _openLog(tester, _set(measure: SetMeasure.time, amount: 60));

      expect(find.byKey(const Key('log_set_add_distance')), findsOneWidget);
      await _tap(tester, find.byKey(const Key('log_set_add_calories')));
      await _type(tester, 'log_set_calories', '21');
      await _tap(tester, find.byKey(const Key('log_set_save')));
      expect(saved.last, (reps: null, weightKg: null, durationS: 60.0, distanceM: null, calories: 21.0));
    });

    testWidgets('on a phone, a distance for time with an added measure fits the sheet', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final saved = await _openLog(tester, _set(measure: SetMeasure.distance, amount: 2000, score: SetMeasure.time));
      await _tap(tester, find.byKey(const Key('log_set_add_calories')));
      await _tap(tester, find.byKey(const Key('log_set_distance_unit')));
      expect(find.byTooltip('Switch to km'), findsOneWidget);
      await _tap(tester, find.byKey(const Key('log_set_save')));
      expect(saved.single.distanceM, 2000);
    });

    testWidgets('a reps set with a load offers no extra measures', (tester) async {
      await _openLog(tester, _set(measure: SetMeasure.reps, weightMode: 'absolute', kg: 100));
      expect(find.byKey(const Key('log_set_reps')), findsOneWidget);
      expect(find.byKey(const Key('log_set_add_time')), findsNothing);
    });
  });

  group('finishing', () {
    Future<void> pumpSummary(WidgetTester tester, Workout workout, {bool readOnly = false}) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [distanceUnitProvider.overrideWithValue(DistanceUnit.metric)],
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: WorkoutSummary(workout: workout, unit: 'kg', readOnly: readOnly, onLog: (_, _, _) {}),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('a score nobody recorded gets a card, which names it', (tester) async {
      await pumpSummary(tester, _workout([
        _set(measure: SetMeasure.distance, amount: 500, score: SetMeasure.time),
        _set(id: 's2', measure: SetMeasure.distance, amount: 500, score: SetMeasure.time, status: SetStatus.done, actualDistanceM: 500, actualDurationS: 102),
      ]));
      expect(find.byKey(const Key('finish_needs_score')), findsOneWidget);
      expect(find.text('1 set needs a time'), findsOneWidget);
      expect(find.text('500 m · 1:42'), findsOneWidget);
      // No load to total on a session of rows: distance instead.
      expect(find.text('kg lifted'), findsNothing);
      expect(find.text('km'), findsOneWidget);
      expect(find.text('1'), findsWidgets); // 1 km over the two sets
    });

    testWidgets('a finished session shows no card', (tester) async {
      await pumpSummary(
        tester,
        _workout([_set(measure: SetMeasure.distance, amount: 500, score: SetMeasure.time, status: SetStatus.done, logged: false, actualDistanceM: 500)], status: 'finished'),
        readOnly: true,
      );
      expect(find.byKey(const Key('finish_needs_score')), findsNothing);
    });

    test('totals: loadless sets add no load, and distance and calories add up', () {
      final t = workoutTotals(_workout([
        _set(measure: SetMeasure.distance, amount: 500, score: SetMeasure.time),
        _set(id: 's2', measure: SetMeasure.distance, amount: 500, status: SetStatus.done, actualDistanceM: 520, actualCalories: 30),
        _set(id: 's3', measure: SetMeasure.calories, amount: 15, status: SetStatus.skipped),
        _set(id: 's4', measure: SetMeasure.calories, amount: 15),
      ], pinned: DistanceUnit.metric));
      expect(t.volumeKg, 0);
      expect(t.distanceM, 1020);
      expect(t.calories, 45);
      expect((t.done, t.total), (3, 4));
      expect(t.distanceUnit, DistanceUnit.metric);
    });

    test("totals read in the sets' own unit when they agree, else the lifter's", () {
      final miles = workoutTotals(_workout([
        _set(measure: SetMeasure.distance, amount: 1609.344, distanceUnit: DistanceUnit.imperial),
        _set(id: 's2', measure: SetMeasure.distance, amount: 1609.344, distanceUnit: DistanceUnit.imperial),
      ]));
      expect(miles.distanceUnit, DistanceUnit.imperial, reason: 'a run written in miles totals in miles');

      final mixed = workoutTotals(_workout([
        _set(measure: SetMeasure.distance, amount: 1609.344, distanceUnit: DistanceUnit.imperial),
        _set(id: 's2', measure: SetMeasure.distance, amount: 600),
      ]));
      expect(mixed.distanceUnit, isNull);
    });

    testWidgets('a set written in miles reads in miles on the finish summary', (tester) async {
      await pumpSummary(tester, _workout([
        _set(measure: SetMeasure.distance, amount: 1609.344, distanceUnit: DistanceUnit.imperial),
      ]));
      expect(find.text('1 mi'), findsOneWidget);
      expect(find.textContaining('km'), findsNothing);
    });

    test('scoreMissing: only a named score with nothing in it', () {
      expect(scoreMissing(_set(measure: SetMeasure.distance, score: SetMeasure.time)), isTrue);
      expect(scoreMissing(_set(measure: SetMeasure.distance, score: SetMeasure.time, actualDurationS: 90)), isFalse);
      expect(scoreMissing(_set(measure: SetMeasure.distance)), isFalse);
      expect(scoreMissing(_set(measure: SetMeasure.distance, score: SetMeasure.time, status: SetStatus.skipped)), isFalse);
    });
  });
}
