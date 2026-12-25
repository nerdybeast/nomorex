import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nomorex/core/utils/weight_converter.dart';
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

/// One logging call as the stub records it: save, skip or clear.
typedef _Logged = ({String action, String setId, int? reps, double? rpe, double? weightKg});

class _StubExercisesNotifier extends ExercisesNotifier {
  @override
  Future<List<Exercise>> build() async => const [];
}

class _StubDetail extends WorkoutDetailNotifier {
  _StubDetail(this._workout, this.logged);
  final Workout _workout;
  final List<_Logged> logged;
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
      logged.add((action: 'save', setId: setId, reps: reps, rpe: rpe, weightKg: weightKg));
  @override
  Future<void> skipSet(String setId) async =>
      logged.add((action: 'skip', setId: setId, reps: null, rpe: null, weightKg: null));
  @override
  Future<void> clearSetLog(String setId) async =>
      logged.add((action: 'clear', setId: setId, reps: null, rpe: null, weightKg: null));
}

class _NoHistory extends FinishedWorkoutsNotifier {
  @override
  Future<List<Workout>> build() async => const [];
}

Workout _workout({required String status, required List<WorkoutSet> sets}) => Workout(
      id: 'w1',
      userId: 'u1',
      title: 'Squat day',
      date: DateTime(2026, 11, 5),
      updatedAt: DateTime(2026, 11, 5),
      workoutGroupId: 'g1',
      status: status,
      startedAt: status == 'not_started' ? null : DateTime(2026, 11, 5, 9),
      pausedAt: status == 'paused' ? DateTime(2026, 11, 5, 9, 30) : null,
      finishedAt: status == 'finished' ? DateTime(2026, 11, 5, 10) : null,
      exercises: [
        WorkoutExercise(id: 'we1', workoutId: 'w1', exerciseId: 'e1', exerciseName: 'Back Squat', position: 0, sets: sets),
      ],
    );

WorkoutSet _set(
  String id, {
  int position = 0,
  String weightMode = 'absolute',
  double? rpeMin,
  int? actualReps,
  double? actualRpe,
  double? actualWeightKg,
  SetStatus status = SetStatus.pending,
  bool logged = true,
  double? percentage,
}) =>
    WorkoutSet(
      id: id,
      workoutExerciseId: 'we1',
      position: position,
      weightMode: weightMode,
      targetReps: 5,
      absoluteWeightKg: weightMode == 'absolute' ? 100 : null,
      percentage: percentage,
      rpeMin: rpeMin,
      actualReps: actualReps,
      actualRpe: actualRpe,
      actualWeightKg: actualWeightKg,
      status: status,
      loggedAt: status != SetStatus.pending && logged ? DateTime(2026, 11, 5, 9, 10) : null,
    );

/// Bounded pumps: a live session renders a timer, which can keep
/// pumpAndSettle from ever settling.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
}

Future<List<_Logged>> _pumpDetail(WidgetTester tester, Workout workout, {String unit = 'kg'}) async {
  final logged = <_Logged>[];
  await tester.pumpWidget(ProviderScope(
    overrides: [
      workoutDetailProvider('w1').overrideWith(() => _StubDetail(workout, logged)),
      oneRepMaxProvider.overrideWith((ref) async => const {}),
      oneRepMaxByNameProvider.overrideWith((ref) async => const {}),
      exercisesProvider.overrideWith(() => _StubExercisesNotifier()),
      finishedWorkoutsProvider.overrideWith(() => _NoHistory()),
      unitPreferenceProvider.overrideWithValue(unit),
    ],
    child: const MaterialApp(home: WorkoutDetailScreen(workoutId: 'w1')),
  ));
  await _settle(tester);
  return logged;
}

Future<void> _openLog(WidgetTester tester, String setId) async {
  final chip = find.byKey(ValueKey('set_log_$setId'));
  await tester.ensureVisible(chip);
  await tester.tap(chip);
  await _settle(tester);
}

String _stepperText(WidgetTester tester, String key) => tester
    .widget<TextField>(find.descendant(of: find.byKey(Key(key)), matching: find.byType(TextField)))
    .controller!
    .text;

Future<void> _tapIn(WidgetTester tester, String key, IconData icon, {int times = 1}) async {
  final button = find.descendant(of: find.byKey(Key(key)), matching: find.byIcon(icon));
  await tester.ensureVisible(button);
  for (var i = 0; i < times; i++) {
    await tester.tap(button);
    await tester.pump();
  }
}

Future<void> _tapEffort(WidgetTester tester, int repsLeft) async {
  final choice = find.byKey(Key('log_set_effort_$repsLeft'));
  await tester.ensureVisible(choice);
  await tester.tap(choice);
  await tester.pump();
}

Future<void> _save(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(const Key('log_set_save')));
  await tester.tap(find.byKey(const Key('log_set_save')));
  await _settle(tester);
}

void main() {
  testWidgets('a live set offers "Log"; the sheet starts at the prescription, so Save logs it as prescribed',
      (tester) async {
    final logged = await _pumpDetail(tester, _workout(status: 'in_progress', sets: [_set('s1')]));

    expect(find.text('Log'), findsOneWidget);
    expect(find.byType(Checkbox), findsNothing, reason: 'the checkbox is gone');
    await _openLog(tester, 's1');
    expect(find.text('Log set 1'), findsOneWidget);
    expect(_stepperText(tester, 'log_set_reps'), '5');
    expect(_stepperText(tester, 'log_set_weight'), '100');
    expect(find.text('Clear log'), findsNothing);
    expect(find.byKey(const Key('log_set_weight_delta')), findsNothing);
    expect(logged, isEmpty, reason: 'opening the sheet saves nothing');

    await _save(tester);
    expect(logged, [(action: 'save', setId: 's1', reps: 5, rpe: null, weightKg: 100.0)]);
  });

  testWidgets('fewer reps are saved as logged', (tester) async {
    final logged = await _pumpDetail(tester, _workout(status: 'in_progress', sets: [_set('s1')]));
    await _openLog(tester, 's1');
    await _tapIn(tester, 'log_set_reps', Icons.remove);
    await _save(tester);
    expect(logged.single.reps, 4);
  });

  testWidgets('a changed weight says how far from the prescription and can go back to it', (tester) async {
    final logged = await _pumpDetail(tester, _workout(status: 'paused', sets: [_set('s1')]));
    await _openLog(tester, 's1');
    await _tapIn(tester, 'log_set_weight', Icons.remove, times: 2);
    expect(find.text('−5 kg from prescribed'), findsOneWidget);

    await tester.tap(find.byKey(const Key('log_set_use_prescribed')));
    await tester.pump();
    expect(_stepperText(tester, 'log_set_weight'), '100');
    expect(find.byKey(const Key('log_set_weight_delta')), findsNothing);

    await _tapIn(tester, 'log_set_weight', Icons.remove);
    await _save(tester);
    expect(logged.single.weightKg, 97.5);
  });

  testWidgets('a lbs user sees the load in lbs, and an untouched weight is saved as the exact kg', (tester) async {
    final logged = await _pumpDetail(tester, _workout(status: 'paused', sets: [_set('s1')]), unit: 'lbs');
    await _openLog(tester, 's1');
    expect(find.text('Weight (lbs)'), findsOneWidget);
    expect(_stepperText(tester, 'log_set_weight'), '220.5');
    await _save(tester);
    expect(logged.single.weightKg, 100.0, reason: 'not 220.5 lbs converted back (100.017 kg)');
  });

  group('"both" units', () {
    testWidgets('the weight can be adjusted in either unit, with the other shown under it', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final logged = await _pumpDetail(tester, _workout(status: 'paused', sets: [_set('s1')]), unit: 'both');
      await _openLog(tester, 's1');

      expect(tester.takeException(), isNull, reason: 'label, toggle and stepper fit a phone row');
      expect(find.textContaining('5 × 220 lbs / 100 kg', findRichText: true), findsWidgets, reason: 'the prescription in both units');
      expect(find.byKey(const Key('log_set_unit')), findsOneWidget);
      expect(_stepperText(tester, 'log_set_weight_kg'), '100');
      expect(find.text('= 220.5 lbs'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Pounds'));
      await tester.pump();
      expect(_stepperText(tester, 'log_set_weight_lbs'), '220.5');
      expect(find.text('= 100 kg'), findsOneWidget);
      await _tapIn(tester, 'log_set_weight_lbs', Icons.remove);
      expect(_stepperText(tester, 'log_set_weight_lbs'), '215.5');
      expect(find.text('−5 lbs from prescribed'), findsOneWidget);

      // Back to kg: the same weight, converted.
      await tester.tap(find.bySemanticsLabel('Kilograms'));
      await tester.pump();
      expect(_stepperText(tester, 'log_set_weight_kg'), '97.7');

      await _save(tester);
      expect(logged.single.weightKg, closeTo(lbsToKg(215.5), 0.001));
    });

    testWidgets('switching units without changing the weight still saves the exact kg', (tester) async {
      final logged = await _pumpDetail(tester, _workout(status: 'paused', sets: [_set('s1')]), unit: 'both');
      await _openLog(tester, 's1');
      await tester.tap(find.bySemanticsLabel('Pounds'));
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('Kilograms'));
      await tester.pump();
      await _save(tester);
      expect(logged.single.weightKg, 100.0);
    });

    testWidgets('a set logged with a different weight shows it in both units', (tester) async {
      await _pumpDetail(
        tester,
        _workout(status: 'paused', sets: [_set('s1', actualReps: 5, actualWeightKg: 90, status: SetStatus.done)]),
        unit: 'both',
      );
      expect(find.text('5 × 198 lbs / 90 kg'), findsOneWidget);
    });
  });

  testWidgets('a percentage set with no 1RM offers "Add weight" instead of guessing one', (tester) async {
    final logged = await _pumpDetail(
      tester,
      _workout(status: 'paused', sets: [_set('s1', weightMode: 'percentage', percentage: 70)]),
    );
    await _openLog(tester, 's1');
    expect(find.byKey(const Key('log_set_weight')), findsNothing);
    await _save(tester);
    expect(logged.single.weightKg, isNull);
  });

  testWidgets('a set with no prescribed weight starts at the one last logged', (tester) async {
    final logged = await _pumpDetail(
      tester,
      _workout(status: 'paused', sets: [
        _set('s1', weightMode: 'open', actualReps: 5, actualWeightKg: 62.5, status: SetStatus.done),
        _set('s2', position: 1, weightMode: 'open'),
        _set('s3', position: 2, weightMode: 'percentage', percentage: 70),
      ]),
    );
    await _openLog(tester, 's3');
    expect(_stepperText(tester, 'log_set_weight'), '62.5', reason: 'a percentage with no 1RM too');
    await tester.tap(find.byTooltip('Close'));
    await _settle(tester);

    await _openLog(tester, 's2');
    expect(_stepperText(tester, 'log_set_weight'), '62.5');
    expect(find.text('Save'), findsOneWidget);
    await _save(tester);
    expect(logged.single, (action: 'save', setId: 's2', reps: 5, rpe: null, weightKg: 62.5));
  });

  testWidgets('the effort question saves its answer as RPE, never prefilled from the target', (tester) async {
    final logged = await _pumpDetail(tester, _workout(status: 'paused', sets: [_set('s1', rpeMin: 6)]));

    await _openLog(tester, 's1');
    expect(find.text('How many more could you have done?'), findsOneWidget);
    expect(find.text("Optional. Leave it blank if you'd rather not say."), findsOneWidget);

    await _tapEffort(tester, 1);
    expect(find.text('1 more · RPE 9'), findsOneWidget);
    await _save(tester);
    expect(logged.single.rpe, 9);
    expect(logged.single.reps, 5);
  });

  for (final (left, rpe) in [(0, 10.0), (2, 8.0), (3, 7.0)]) {
    testWidgets('answer $left saves RPE ${rpe.round()}', (tester) async {
      final logged = await _pumpDetail(tester, _workout(status: 'paused', sets: [_set('s1')]));
      await _openLog(tester, 's1');
      await _tapEffort(tester, left);
      await _save(tester);
      expect(logged.single.rpe, rpe);
    });
  }

  testWidgets('Clear leaves the effort unsaid', (tester) async {
    final logged = await _pumpDetail(tester, _workout(status: 'paused', sets: [_set('s1')]));
    await _openLog(tester, 's1');
    await _tapEffort(tester, 2);
    await tester.tap(find.byKey(const Key('log_set_effort_clear')));
    await tester.pump();
    await _save(tester);
    expect(logged.single.rpe, isNull);
  });

  testWidgets('fewer reps than prescribed starts at None', (tester) async {
    final logged = await _pumpDetail(tester, _workout(status: 'paused', sets: [_set('s1')]));
    await _openLog(tester, 's1');
    await _tapIn(tester, 'log_set_reps', Icons.remove);
    expect(find.text('You got fewer reps than prescribed, so this starts at None · RPE 10'), findsOneWidget);
    await _save(tester);
    expect(logged.single, (action: 'save', setId: 's1', reps: 4, rpe: 10.0, weightKg: 100.0));
  });

  testWidgets('after a miss the lifter can change None', (tester) async {
    final logged = await _pumpDetail(tester, _workout(status: 'paused', sets: [_set('s1')]));
    await _openLog(tester, 's1');
    await _tapIn(tester, 'log_set_reps', Icons.remove);
    await _tapEffort(tester, 1);
    await _save(tester);
    expect(logged.single.rpe, 9);
  });

  testWidgets('an older RPE with no exact choice shows the nearest and saves unchanged', (tester) async {
    final logged = await _pumpDetail(
      tester,
      _workout(status: 'paused', sets: [_set('s1', actualReps: 5, actualRpe: 8.5, actualWeightKg: 100, status: SetStatus.done)]),
    );
    await _openLog(tester, 's1');
    expect(find.text('1 more · RPE 9'), findsOneWidget);
    await _save(tester);
    expect(logged.single.rpe, 8.5);
  });

  testWidgets('the info icon and the live workout link both explain RPE', (tester) async {
    await _pumpDetail(tester, _workout(status: 'paused', sets: [_set('s1')]));

    await tester.ensureVisible(find.byKey(const Key('workout_rpe_info')));
    await tester.tap(find.byKey(const Key('workout_rpe_info')));
    await _settle(tester);
    expect(find.text('What is RPE?'), findsOneWidget);
    expect(find.text('The rule: 10 minus the reps you had left.'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('rpe_info_done')));
    await tester.tap(find.byKey(const Key('rpe_info_done')));
    await _settle(tester);
    expect(find.byKey(const Key('rpe_info')), findsNothing);

    await _openLog(tester, 's1');
    await tester.ensureVisible(find.byKey(const Key('log_set_rpe_info')));
    await tester.tap(find.byKey(const Key('log_set_rpe_info')));
    await _settle(tester);
    expect(find.byKey(const Key('rpe_info')), findsOneWidget);
  });

  testWidgets('closing the sheet logs nothing', (tester) async {
    final logged = await _pumpDetail(tester, _workout(status: 'paused', sets: [_set('s1')]));
    await _openLog(tester, 's1');
    await tester.tap(find.byTooltip('Close'));
    await _settle(tester);
    expect(logged, isEmpty);
  });

  testWidgets('Skip set skips the set', (tester) async {
    final logged = await _pumpDetail(tester, _workout(status: 'paused', sets: [_set('s1')]));
    await _openLog(tester, 's1');
    await tester.tap(find.byKey(const Key('log_set_skip')));
    await _settle(tester);
    expect(logged.single.action, 'skip');
  });

  testWidgets('a skipped set reads "Skipped" and Un-skip clears it', (tester) async {
    final again = await _pumpDetail(
      tester,
      _workout(status: 'paused', sets: [_set('s1', status: SetStatus.skipped)]),
    );
    expect(find.text('Skipped'), findsOneWidget);
    await _openLog(tester, 's1');
    expect(find.text('Clear log'), findsNothing);
    await tester.tap(find.byKey(const Key('log_set_unskip')));
    await _settle(tester);
    expect(again.single.action, 'clear');
  });

  testWidgets('a set logged as prescribed reads "Done"', (tester) async {
    await _pumpDetail(
      tester,
      _workout(status: 'paused', sets: [_set('s1', actualReps: 5, actualWeightKg: 100, status: SetStatus.done)]),
    );
    expect(find.text('Done'), findsOneWidget);
    expect(find.byIcon(Icons.check), findsOneWidget);
  });

  testWidgets('a logged set shows what differed and can be cleared', (tester) async {
    final logged = await _pumpDetail(
      tester,
      _workout(status: 'paused', sets: [
        _set('s1', actualReps: 4, actualRpe: 8, actualWeightKg: 100, status: SetStatus.done),
        _set('s2', position: 1, actualReps: 5, actualWeightKg: 90, status: SetStatus.done),
      ]),
    );

    expect(find.text('4/5 · RPE 8'), findsOneWidget);
    expect(find.text('5 × 90 kg'), findsOneWidget);
    await _openLog(tester, 's1');
    expect(_stepperText(tester, 'log_set_reps'), '4');
    expect(find.text('2 more · RPE 8'), findsOneWidget);

    await tester.tap(find.byKey(const Key('log_set_clear')));
    await _settle(tester);
    expect(logged.single.action, 'clear');
  });

  testWidgets('a finished session shows only what differed, read-only', (tester) async {
    await _pumpDetail(
      tester,
      _workout(status: 'finished', sets: [
        _set('s1', actualReps: 5, actualRpe: 8.5, actualWeightKg: 100, status: SetStatus.done),
        // Assumed done as prescribed when it finished: nothing to say.
        _set('s2', position: 1, actualReps: 5, actualWeightKg: 100, status: SetStatus.done, logged: false),
        _set('s3', position: 2, status: SetStatus.skipped),
      ]),
    );
    expect(find.text('RPE 8.5'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'RPE 8.5'), findsNothing);
    expect(find.byKey(const ValueKey('set_log_s2')), findsNothing);
    expect(find.text('Skipped'), findsOneWidget);
    expect(find.text('Log'), findsNothing);
  });

  testWidgets('a session that has not started offers no log', (tester) async {
    await _pumpDetail(tester, _workout(status: 'not_started', sets: [_set('s1')]));
    expect(find.text('Log'), findsNothing);
  });

  group('open load', () {
    testWidgets('the sheet logs the weight used, starting at 0', (tester) async {
      final logged = await _pumpDetail(tester, _workout(status: 'paused', sets: [_set('s1', weightMode: 'open')]));

      await _openLog(tester, 's1');
      expect(find.text('Weight (kg)'), findsOneWidget);
      expect(_stepperText(tester, 'log_set_weight'), '0');
      await _tapIn(tester, 'log_set_weight', Icons.add, times: 4);
      await _save(tester);
      expect(logged.single.weightKg, 10.0);
    });

    testWidgets('a typed weight is saved without pressing Done', (tester) async {
      // iOS's number pad has no Done key: the user types and taps Save.
      final logged = await _pumpDetail(tester, _workout(status: 'paused', sets: [_set('s1', weightMode: 'open')]));
      await _openLog(tester, 's1');
      await tester.enterText(
        find.descendant(of: find.byKey(const Key('log_set_weight')), matching: find.byType(TextField)),
        '100',
      );
      await tester.pump();
      await _save(tester);
      expect(logged.single.weightKg, 100.0);
    });

    testWidgets('a lbs user logs in lbs and it is saved in kg', (tester) async {
      final logged = await _pumpDetail(
        tester,
        _workout(status: 'paused', sets: [_set('s1', weightMode: 'open')]),
        unit: 'lbs',
      );
      await _openLog(tester, 's1');
      expect(find.text('Weight (lbs)'), findsOneWidget);
      await _tapIn(tester, 'log_set_weight', Icons.add);
      await _save(tester);
      expect(logged.single.weightKg, closeTo(lbsToKg(5), 0.001));
    });

    testWidgets('a logged weight shows on the chip', (tester) async {
      await _pumpDetail(
        tester,
        _workout(status: 'paused', sets: [_set('s1', weightMode: 'open', actualReps: 5, actualWeightKg: 20, status: SetStatus.done)]),
      );
      expect(find.text('5 × 20 kg'), findsOneWidget);
    });
  });

  testWidgets('the log chip is the set\'s one control, named for the set', (tester) async {
    final handle = tester.ensureSemantics();
    await _pumpDetail(tester, _workout(status: 'paused', sets: [
      _set('s1'),
      _set('s2', position: 1, actualReps: 5, actualWeightKg: 100, status: SetStatus.done),
    ]));

    final chip = tester.getSemantics(find.byKey(const ValueKey('set_log_s1')));
    expect(chip.label, 'Log set 1');
    expect(chip.flagsCollection.isButton, isTrue);
    expect(tester.getSemantics(find.byKey(const ValueKey('set_log_s2'))).label, 'set 2 done as prescribed. Edit');
    expect(find.byType(Checkbox), findsNothing);
    handle.dispose();
  });

  testWidgets('on a phone the reps × load line keeps its own line and the chip sits under it', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _pumpDetail(tester, _workout(status: 'paused', sets: [_set('s1', weightMode: 'open', rpeMin: 7)]));

    expect(tester.takeException(), isNull);
    final main = tester.getRect(find.byKey(const ValueKey('set_main_s1')));
    final chip = tester.getRect(find.byKey(const ValueKey('set_log_s1')));
    expect(chip.top, greaterThanOrEqualTo(main.bottom - 1));
  });

  testWidgets('on a wide screen the chip ends the main line instead', (tester) async {
    tester.view.physicalSize = const Size(1000, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _pumpDetail(tester, _workout(status: 'paused', sets: [_set('s1')]));

    final main = tester.getCenter(find.byKey(const ValueKey('set_main_s1')));
    final chip = tester.getCenter(find.byKey(const ValueKey('set_log_s1')));
    expect((chip.dy - main.dy).abs(), lessThan(6));
    expect(chip.dx, greaterThan(main.dx));
  });

}
