import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nomorex/core/theme/app_theme.dart';
import 'package:nomorex/core/utils/one_rep_max_formula.dart';
import 'package:nomorex/core/utils/weight_converter.dart';
import 'package:nomorex/features/personal_bests/models/personal_best.dart';
import 'package:nomorex/features/personal_bests/providers/personal_bests_provider.dart';
import 'package:nomorex/features/profile/providers/profile_provider.dart';
import 'package:nomorex/features/workouts/models/workout.dart';
import 'package:nomorex/features/workouts/models/workout_exercise.dart';
import 'package:nomorex/features/workouts/models/workout_set.dart';
import 'package:nomorex/features/workouts/providers/finished_workouts_provider.dart';
import 'package:nomorex/features/workouts/providers/one_rep_max_provider.dart';
import 'package:nomorex/features/workouts/providers/workout_detail_provider.dart';
import 'package:nomorex/features/workouts/screens/finish_workout_screen.dart';
import 'package:nomorex/features/workouts/utils/set_result.dart';
import 'package:nomorex/shared/models/one_rep_max.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../personal_bests/fake_personal_bests.dart';

final _today = DateTime(2026, 12, 27, 10);

WorkoutSet _set(String id, double lbs, int reps, {bool logged = true}) => WorkoutSet(
      id: id,
      workoutExerciseId: 'we',
      position: int.parse(id.substring(1)),
      weightMode: 'absolute',
      absoluteWeightKg: lbsToKg(lbs),
      targetReps: reps,
      status: logged ? SetStatus.done : SetStatus.pending,
      loggedAt: logged ? _today : null,
      actualWeightKg: logged ? lbsToKg(lbs) : null,
      actualReps: logged ? reps : null,
    );

Workout _workout(List<WorkoutSet> sets, {String id = 'w1', DateTime? pausedAt}) => Workout(
      id: id,
      userId: 'u1',
      title: 'Squat Day',
      date: _today,
      updatedAt: _today,
      workoutGroupId: 'g',
      pausedAt: pausedAt,
      exercises: [
        WorkoutExercise(
          id: 'we',
          workoutId: id,
          exerciseId: 'squat',
          exerciseName: 'Back Squat',
          position: 0,
          sets: sets,
        ),
      ],
    );

class _Detail extends WorkoutDetailNotifier {
  _Detail(this._workout, this._log);
  final Workout _workout;
  final List<String> _log;

  @override
  Future<Workout> build(String workoutId) async => _workout;

  @override
  Future<void> finishWorkout({
    String? sessionNotes,
    Map<String, ResolvedLoad> resolved = const {},
    DateTime? startedAt,
    DateTime? finishedAt,
  }) async =>
      _log.add('finished');

  @override
  Future<void> logSet(
    String setId, {
    required int? reps,
    required double? rpe,
    required double? weightKg,
    double? durationS,
    double? distanceM,
    double? calories,
  }) async {
    _log.add('logged $setId');
    state = AsyncData(
      _workoutOf([
        for (final s in _workout.exercises.single.sets)
          s.id == setId ? _set(s.id, kgToLbs(s.absoluteWeightKg!), s.targetReps!) : s,
      ]),
    );
  }
}

Workout _workoutOf(List<WorkoutSet> sets) => _workout(sets);

class _Finished extends FinishedWorkoutsNotifier {
  _Finished(this._items);
  final List<Workout> _items;
  @override
  Future<List<Workout>> build() async => _items;
}

Future<List<String>> _pump(
  WidgetTester tester,
  FakePersonalBests maxes,
  List<WorkoutSet> sets, {
  List<Workout> finished = const [],
  DateTime? pausedAt,
  ThemeData? theme,
  Size size = const Size(390, 1600),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final log = <String>[];
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, _) => const Scaffold(body: Text('detail'))),
      GoRoute(path: '/finish', builder: (_, _) => const FinishWorkoutScreen(workoutId: 'w1')),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        workoutDetailProvider('w1').overrideWith(() => _Detail(_workout(sets, pausedAt: pausedAt), log)),
        personalBestsProvider.overrideWith(() => maxes),
        finishedWorkoutsProvider.overrideWith(() => _Finished(finished)),
        oneRepMaxProvider.overrideWith((ref) async => const <String, OneRepMax>{}),
        oneRepMaxByNameProvider.overrideWith((ref) async => const <String, OneRepMax>{}),
        unitPreferenceProvider.overrideWithValue('both'),
        oneRepMaxFormulaProvider.overrideWithValue(OneRepMaxFormula.brzycki),
      ],
      child: MaterialApp.router(routerConfig: router, theme: theme),
    ),
  );
  router.push('/finish');
  await tester.pumpAndSettle();
  return log;
}

Future<void> _tap(WidgetTester tester, Key key) async {
  await tester.ensureVisible(find.byKey(key));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(key));
  await tester.pumpAndSettle();
}

Future<void> _save(WidgetTester tester) => _tap(tester, const Key('finish_save'));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final pr = squatEntry('pr', lbsToKg(315), DateTime(2025, 6, 13));
  final current = squatEntry('cur', lbsToKg(290), DateTime(2026, 12, 12), kind: MaxKind.current);
  final record = [_set('s0', 255, 3), _set('s1', 320, 1)];

  testWidgets('a new PR is celebrated, and Use saves it as the current max with the workout', (tester) async {
    final maxes = FakePersonalBests([pr, current]);
    final log = await _pump(tester, maxes, record);

    expect(find.text('New all-time PR'), findsOneWidget);
    expect(find.text('1 rep · 5 lbs over your PR from Jun 13, 2025'), findsOneWidget);
    expect(find.text('PR'), findsOneWidget);
    await _tap(tester, const Key('milestone_use'));
    expect(find.text('Current max becomes 320 lbs when you save.'), findsOneWidget);
    expect(maxes.added, isEmpty);

    await _save(tester);
    expect(log, ['finished']);
    final saved = maxes.added.single;
    expect((saved.kind, saved.setsCurrentMax, saved.sourceWorkoutSetId), (MaxKind.record, true, 's1'));
    expect(find.text('detail'), findsOneWidget);
  });

  testWidgets("a PR is dated the day the workout finished, and used as the max from today", (tester) async {
    final maxes = FakePersonalBests([pr, current]);
    final yesterday = DateTime.now().subtract(const Duration(days: 1));
    await _pump(tester, maxes, record, pausedAt: yesterday);
    await _tap(tester, const Key('milestone_use'));
    await _save(tester);
    final saved = maxes.added.single;
    expect(DateUtils.isSameDay(saved.date, yesterday), isTrue);
    expect(DateUtils.isSameDay(saved.currentMaxOn, DateTime.now()), isTrue);
  });

  testWidgets('a PR is saved without an answer, leaving the current max alone', (tester) async {
    final maxes = FakePersonalBests([pr, current]);
    await _pump(tester, maxes, record);
    await _save(tester);
    expect(maxes.added.single.setsCurrentMax, isFalse);
  });

  testWidgets('310 × 3 is a best set in blue that only offers a current max', (tester) async {
    final maxes = FakePersonalBests([pr, current]);
    await _pump(tester, maxes, [_set('s0', 310, 3)], finished: [
      _workout([_set('s9', 285, 3)], id: 'old'),
    ]);

    expect(find.text('Your best set of 3 yet'), findsOneWidget);
    expect(find.text('Best 3'), findsOneWidget);
    expect(find.text('3 reps · points to a max of about 328 lbs'), findsOneWidget);
    expect(find.textContaining('stays 315 lbs until you lift more'), findsOneWidget);
    await _tap(tester, const Key('milestone_keep'));
    expect(find.text('Current max stays 290 lbs.'), findsOneWidget);
    await _tap(tester, const Key('milestone_undo'));
    await _tap(tester, const Key('milestone_use'));
    await _save(tester);

    final saved = maxes.added.single;
    expect((kgToLbs(saved.weightKg).round(), saved.reps, saved.setsCurrentMax), (310, 3, true));
  });

  testWidgets('Keep on a best set saves nothing', (tester) async {
    final maxes = FakePersonalBests([pr, current]);
    await _pump(tester, maxes, [_set('s0', 310, 3)]);
    expect(find.text('Over your current max'), findsOneWidget);
    await _tap(tester, const Key('milestone_keep'));
    await _save(tester);
    expect(maxes.added, isEmpty);
  });

  testWidgets('a PR nobody logged is only counted once the lifter says so', (tester) async {
    final maxes = FakePersonalBests([pr, current]);
    final log = await _pump(tester, maxes, [_set('s0', 255, 3), _set('s1', 315, 2, logged: false)]);

    expect(find.text('Did you get 315 lbs × 2?'), findsOneWidget);
    expect(find.text('New all-time PR'), findsNothing);
    await _tap(tester, const Key('milestone_missed'));
    expect(find.textContaining('Not counted as a PR. Tap Back Squat set 2'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    await _tap(tester, const Key('milestone_got_it'));

    expect(log, ['logged s1']);
    expect(find.text('New all-time PR'), findsOneWidget);
    expect(find.text('2 reps · one more rep than your best'), findsOneWidget);
  });

  testWidgets('saving without answering that question claims no PR', (tester) async {
    final maxes = FakePersonalBests([pr, current]);
    await _pump(tester, maxes, [_set('s0', 315, 2, logged: false)]);
    await _save(tester);
    expect(maxes.added, isEmpty);
  });

  testWidgets('a first lift is saved quietly, and only the switch makes it the current max', (tester) async {
    final maxes = FakePersonalBests();
    await _pump(tester, maxes, [_set('s0', 225, 5)]);

    expect(find.text('First PR'), findsOneWidget);
    expect(find.text('New all-time PR'), findsNothing);
    await _tap(tester, const ValueKey('first_pr_max_squat'));
    await _save(tester);
    expect((maxes.added.single.kind, maxes.added.single.setsCurrentMax), (MaxKind.record, true));
  });

  testWidgets('a PR that fails to save never loses the workout', (tester) async {
    final log = await _pump(tester, FakePersonalBests([pr, current], true), record);
    await _save(tester);
    expect(log, ['finished']);
    expect(find.textContaining("Workout saved, but your Back Squat PR wasn't"), findsOneWidget);
    expect(find.text('detail'), findsOneWidget);
  });

  for (final (name, theme) in [('light', AppTheme.light()), ('dark', AppTheme.dark())]) {
    testWidgets('fits a narrow phone, $name', (tester) async {
      await _pump(tester, FakePersonalBests([pr, current]), [_set('s0', 310, 3)], theme: theme, size: const Size(320, 700));
      expect(tester.takeException(), isNull);
    });
  }
}
