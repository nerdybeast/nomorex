import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nomorex/core/theme/app_theme.dart';
import 'package:nomorex/core/utils/one_rep_max_formula.dart';
import 'package:nomorex/features/personal_bests/providers/personal_bests_provider.dart';
import 'package:nomorex/features/profile/providers/profile_provider.dart';
import 'package:nomorex/features/programs/widgets/run_max_prompt_sheet.dart';
import 'package:nomorex/features/workouts/models/workout.dart';
import 'package:nomorex/features/workouts/models/workout_exercise.dart';
import 'package:nomorex/features/workouts/models/workout_set.dart';
import 'package:nomorex/features/workouts/providers/finished_workouts_provider.dart';
import 'package:nomorex/features/workouts/providers/one_rep_max_provider.dart';
import 'package:nomorex/features/workouts/providers/workout_detail_provider.dart';
import 'package:nomorex/features/workouts/screens/save_logged_workout_screen.dart';
import 'package:nomorex/features/workouts/screens/workout_detail_screen.dart';
import 'package:nomorex/features/workouts/utils/logged_set.dart';
import 'package:nomorex/features/workouts/utils/set_result.dart';
import 'package:nomorex/shared/models/one_rep_max.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../personal_bests/fake_personal_bests.dart';

WorkoutSet _set(
  String id, {
  double? kg = 100,
  int reps = 5,
  String mode = 'absolute',
  double? percentage,
  SetStatus status = SetStatus.pending,
}) => WorkoutSet(
  id: id,
  workoutExerciseId: 'we',
  position: 0,
  weightMode: mode,
  targetReps: reps,
  absoluteWeightKg: mode == 'absolute' ? kg : null,
  percentage: percentage,
  status: status,
);

Workout _workout({
  List<WorkoutSet>? sets,
  String status = 'not_started',
  bool archived = false,
  String? run,
  String id = 'w1',
  DateTime? finishedAt,
}) => Workout(
  id: id,
  userId: 'u1',
  title: 'Lower Body A',
  notes: 'Heavy day',
  date: DateTime(2026, 12, 30),
  updatedAt: DateTime(2026, 12, 30),
  workoutGroupId: 'g-$id',
  status: status,
  isArchived: archived,
  startedAt: status == 'not_started' ? null : DateTime.now().subtract(const Duration(hours: 1)),
  pausedAt: status == 'paused' ? DateTime.now() : null,
  finishedAt: finishedAt,
  programInstanceId: run,
  programName: run == null ? null : 'Squat Block',
  exercises: [
    WorkoutExercise(
      id: 'we',
      workoutId: id,
      exerciseId: 'squat',
      exerciseName: 'Back Squat',
      position: 0,
      sets: sets ?? [_set('s1'), _set('s2'), _set('s3')],
    ),
  ],
);

class _Detail extends WorkoutDetailNotifier {
  _Detail(this.workout, this.saves);
  final Workout workout;
  final List<Map<String, Object?>> saves;

  @override
  Future<Workout> build(String workoutId) async => workout;

  @override
  Future<void> logFinishedWorkout({
    required DateTime startedAt,
    required DateTime finishedAt,
    required List<Map<String, Object>> logged,
    String? title,
    String? notes,
    String? sessionNotes,
    Map<String, ResolvedLoad> resolved = const {},
    bool planned = false,
  }) async {
    saves.add({'logged': logged, 'title': title, 'notes': notes, 'sessionNotes': sessionNotes, 'planned': planned});
    // As the server saves it: the sets given a result, the rest as prescribed.
    final byId = {for (final l in logged) l['set_id']: l};
    state = AsyncData(
      _workout(
        id: workout.id,
        run: workout.programInstanceId,
        status: 'finished',
        finishedAt: finishedAt,
        sets: [
          for (final s in workout.exercises.single.sets)
            s.withResult(
              status: SetStatus.fromDb(byId[s.id]?['status'] ?? 'done'),
              loggedAt: byId.containsKey(s.id) ? finishedAt : null,
              reps: byId[s.id]?['reps'] as int? ?? s.targetReps,
              weightKg: byId[s.id]?['weight_kg'] as double? ?? resolved[s.id]?.weightKg ?? s.absoluteWeightKg,
            ),
        ],
      ),
    );
  }
}

class _Finished extends MaxEvidenceWorkoutsNotifier {
  _Finished(this.items);
  final List<Workout> items;
  @override
  Future<List<Workout>> build() async => items;
}

Future<List<Map<String, Object?>>> _pump(
  WidgetTester tester,
  Workout workout, {
  FakePersonalBests? maxes,
  Map<String, OneRepMax> oneRepMaxes = const {},
  List<Workout> finished = const [],
  Size size = const Size(390, 1600),
  Brightness brightness = Brightness.light,
  double textScale = 1,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final saves = <Map<String, Object?>>[];
  final router = GoRouter(
    initialLocation: '/workouts/w1',
    routes: [
      GoRoute(
        path: '/workouts/:id',
        builder: (_, s) => WorkoutDetailScreen(workoutId: s.pathParameters['id']!),
      ),
      GoRoute(
        path: '/workouts/:id/done',
        builder: (_, s) => SaveLoggedWorkoutScreen(workoutId: s.pathParameters['id']!, planned: true),
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        workoutDetailProvider('w1').overrideWith(() => _Detail(workout, saves)),
        lastFinishedSessionProvider.overrideWith((ref, args) async => null),
        usualLengthProvider.overrideWith((ref) async => null),
        repBestsProvider.overrideWith((ref, id) async => const []),
        maxEvidenceWorkoutsProvider.overrideWith(() => _Finished(finished)),
        personalBestsProvider.overrideWith(() => maxes ?? FakePersonalBests()),
        oneRepMaxProvider.overrideWith((ref) async => oneRepMaxes),
        oneRepMaxByNameProvider.overrideWith((ref) async => const <String, OneRepMax>{}),
        unitPreferenceProvider.overrideWithValue('kg'),
        oneRepMaxFormulaProvider.overrideWithValue(OneRepMaxFormula.brzycki),
      ],
      child: MaterialApp.router(
        theme: brightness == Brightness.light ? AppTheme.light() : AppTheme.dark(),
        routerConfig: router,
      ),
    ),
  );
  // Bounded: a live workout's timer never settles.
  for (var i = 0; i < 5; i++) {
    await tester.pump();
  }
  return saves;
}

Finder _key(String key) => find.byKey(Key(key));
final _button = _key('workout_already_done');
Finder _row(String id) => find.byKey(ValueKey('finish_set_$id'));

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  group('the button', () {
    for (final (name, workout) in [
      ('in progress', _workout(status: 'in_progress')),
      ('paused', _workout(status: 'paused')),
      ('finished', _workout(status: 'finished', finishedAt: DateTime.now())),
      ('archived', _workout(archived: true)),
    ]) {
      testWidgets('is not on a workout that is $name', (tester) async {
        await _pump(tester, workout);
        expect(find.text('Back Squat'), findsOneWidget);
        expect(_button, findsNothing);
      });
    }

    testWidgets('is on a program day that has not been started', (tester) async {
      await _pump(tester, _workout(run: 'run1'));
      expect(_button, findsOneWidget);
    });
  });

  testWidgets('saving untouched sends no set results and keeps the name and description', (tester) async {
    final saves = await _pump(tester, _workout());
    await _tap(tester, _button);

    expect(find.text('Lower Body A'), findsOneWidget);
    expect(find.text('Did it go as planned?'), findsOneWidget);
    expect(find.text('as planned'), findsNWidgets(3));
    expect(_key('logged_title'), findsNothing);
    expect(_key('logged_description'), findsNothing);

    await tester.enterText(_key('logged_session_notes'), 'Felt good');
    await _tap(tester, _key('logged_save'));

    expect(saves.single, {
      'logged': isEmpty,
      'title': null,
      'notes': null,
      'sessionNotes': 'Felt good',
      'planned': true,
    });
    expect(find.byType(SaveLoggedWorkoutScreen), findsNothing);
    expect(find.byType(WorkoutDetailScreen), findsOneWidget);
    expect(_button, findsNothing, reason: 'it is finished now');
    expect(find.textContaining('Logged for today'), findsOneWidget);
  });

  testWidgets('only the changed and skipped sets are sent as results', (tester) async {
    final saves = await _pump(tester, _workout());
    await _tap(tester, _button);

    await _tap(tester, _row('s2'));
    await _tap(tester, find.bySemanticsLabel('Decrease Reps'));
    await _tap(tester, _key('log_set_save'));
    expect(find.textContaining('planned 5'), findsOneWidget);

    await _tap(tester, _row('s3'));
    await _tap(tester, find.text('Skip set'));
    expect(find.text('Skipped'), findsOneWidget);
    expect(find.text('as planned'), findsOneWidget);
    expect(saves, isEmpty, reason: 'nothing is saved before Save');

    await _tap(tester, _key('logged_save'));
    final logged = saves.single['logged']! as List<Map<String, Object>>;
    expect(logged, hasLength(2));
    expect(logged[0], containsPair('set_id', 's2'));
    expect(logged[0], containsPair('status', 'done'));
    expect(logged[0], containsPair('reps', 4));
    expect(logged[0], containsPair('weight_kg', 100.0));
    expect(logged[1], {'set_id': 's3', 'status': 'skipped'});
  });

  testWidgets('un-skipping a set puts it back to as planned', (tester) async {
    final saves = await _pump(tester, _workout());
    await _tap(tester, _button);
    await _tap(tester, _row('s1'));
    await _tap(tester, find.text('Skip set'));
    await _tap(tester, _row('s1'));
    await _tap(tester, find.text('Un-skip'));

    expect(find.text('as planned'), findsNWidgets(3));
    await _tap(tester, _key('logged_save'));
    expect(saves.single['logged'], isEmpty);
  });

  testWidgets('going back without saving forgets the changes', (tester) async {
    final saves = await _pump(tester, _workout());
    await _tap(tester, _button);
    await _tap(tester, _row('s1'));
    await _tap(tester, find.text('Skip set'));
    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(saves, isEmpty);
    expect(find.text('Start workout'), findsOneWidget);
    await _tap(tester, _button);
    expect(find.text('as planned'), findsNWidgets(3));
  });

  group('a planned set that would be a PR', () {
    FakePersonalBests maxes() => FakePersonalBests([squatEntry('old', 90, DateTime(2026, 11), reps: 5)]);

    testWidgets('is asked about, and Yes logs it and saves the PR', (tester) async {
      final pbs = maxes();
      final saves = await _pump(tester, _workout(sets: [_set('s1')]), maxes: pbs);
      await _tap(tester, _button);
      expect(find.text('Did you get 100 kg × 5?'), findsOneWidget);

      await _tap(tester, _key('milestone_got_it'));
      expect(find.text('Did you get 100 kg × 5?'), findsNothing);
      await _tap(tester, _key('logged_save'));

      expect(
        (saves.single['logged']! as List).single,
        {'set_id': 's1', 'status': 'done', 'reps': 5, 'weight_kg': 100.0},
      );
      expect(pbs.added.single.weightKg, 100);
      expect(pbs.added.single.sourceWorkoutSetId, 's1');
      expect(tester.takeException(), isNull);
    });

    testWidgets('left unanswered saves no PR', (tester) async {
      final pbs = maxes();
      final saves = await _pump(tester, _workout(sets: [_set('s1')]), maxes: pbs);
      await _tap(tester, _button);
      await _tap(tester, _key('logged_save'));
      expect(saves.single['logged'], isEmpty);
      expect(pbs.added, isEmpty);
    });

    testWidgets('No stops asking', (tester) async {
      final pbs = maxes();
      await _pump(tester, _workout(sets: [_set('s1')]), maxes: pbs);
      await _tap(tester, _button);
      await _tap(tester, _key('milestone_missed'));
      expect(find.text('Did you get 100 kg × 5?'), findsNothing);
      await _tap(tester, _key('logged_save'));
      expect(pbs.added, isEmpty);
    });
  });

  testWidgets('an open-load set asks for its weight', (tester) async {
    final saves = await _pump(tester, _workout(sets: [_set('s1', mode: 'open')]));
    await _tap(tester, _button);
    expect(find.text('1 set needs a weight'), findsOneWidget);

    await _tap(tester, _key('finish_add_weight'));
    await _tap(tester, find.bySemanticsLabel('Increase Weight (kg)'));
    await _tap(tester, _key('log_set_save'));
    expect(find.text('1 set needs a weight'), findsNothing);
    await _tap(tester, _key('logged_save'));
    expect((saves.single['logged']! as List).single, containsPair('weight_kg', greaterThan(0)));
  });

  testWidgets('a run session asks about its maxes after saving, as Finish does', (tester) async {
    WorkoutSet pct(String id) => _set(id, mode: 'percentage', percentage: 80, reps: 3);
    Workout hard(String id, int daysAgo) {
      final at = DateTime.now().subtract(Duration(days: daysAgo));
      return _workout(
        id: id,
        run: 'run1',
        status: 'finished',
        finishedAt: at,
        sets: [
          for (var i = 0; i < 3; i++)
            pct('$id-$i').withResult(status: SetStatus.done, loggedAt: at, reps: 2, weightKg: 112),
        ],
      );
    }

    final saves = await _pump(
      tester,
      _workout(run: 'run1', sets: [pct('s1')]),
      maxes: FakePersonalBests([squatEntry('max', 140, DateTime.now().subtract(const Duration(days: 40)))]),
      oneRepMaxes: const {'squat': OneRepMax(kg: 140, isEstimated: false)},
      finished: [hard('a', 7), hard('b', 4)],
    );
    await _tap(tester, _button);
    await _tap(tester, _row('s1'));
    await _tap(tester, find.bySemanticsLabel('Decrease Reps'));
    await _tap(tester, _key('log_set_save'));
    // Bounded: the Save button's spinner turns until the question is answered.
    await tester.tap(_key('logged_save'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(saves, hasLength(1));
    expect(find.byType(RunMaxPromptBody), findsOneWidget);

    await tester.ensureVisible(_key('run_max_prompt_keep'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(_key('run_max_prompt_keep'));
    await tester.pumpAndSettle();
    expect(find.byType(WorkoutDetailScreen), findsOneWidget);
    expect(find.byType(SaveLoggedWorkoutScreen), findsNothing);
  });

  test('a cleared set is sent as done with nothing, so an old log is dropped', () {
    expect(const LoggedSet.cleared().toJson('s'), {'set_id': 's', 'status': 'done'});
  });

  for (final (name, size, scale) in [
    ('phone', const Size(360, 780), 1.0),
    ('phone, large text', const Size(360, 780), 1.6),
    ('wide', const Size(1100, 800), 1.0),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets('fits a $name in ${brightness.name}', (tester) async {
        await _pump(tester, _workout(), size: size, brightness: brightness, textScale: scale);
        await _tap(tester, _button);
        await _tap(tester, _row('s1'));
        await _tap(tester, find.bySemanticsLabel('Decrease Reps'));
        await _tap(tester, _key('log_set_save'));
        expect(find.textContaining('planned 5'), findsOneWidget);
        expect(tester.takeException(), isNull);
        // Every row's chevron sits at the row's end, however long its label.
        for (final id in ['s1', 's2']) {
          final chevron = find.descendant(of: _row(id), matching: find.byIcon(Icons.chevron_right));
          expect(tester.getRect(chevron).right, tester.getRect(_row(id)).right - 16);
        }
      });
    }
  }
}
