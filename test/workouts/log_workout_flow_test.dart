import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nomorex/core/constants/app_constants.dart';
import 'package:nomorex/core/utils/one_rep_max_formula.dart';
import 'package:nomorex/features/exercises/models/exercise.dart';
import 'package:nomorex/features/exercises/providers/exercises_provider.dart';
import 'package:nomorex/features/exercises/providers/recent_exercises_provider.dart';
import 'package:nomorex/features/personal_bests/models/personal_best.dart';
import 'package:nomorex/features/personal_bests/providers/personal_bests_provider.dart';
import 'package:nomorex/features/profile/providers/profile_provider.dart';
import 'package:nomorex/features/workouts/models/workout.dart';
import 'package:nomorex/features/workouts/models/workout_exercise.dart';
import 'package:nomorex/features/workouts/models/workout_set.dart';
import 'package:nomorex/features/workouts/providers/finished_workouts_provider.dart';
import 'package:nomorex/features/workouts/providers/one_rep_max_provider.dart';
import 'package:nomorex/features/workouts/providers/workout_detail_provider.dart';
import 'package:nomorex/features/workouts/providers/workouts_provider.dart';
import 'package:nomorex/features/workouts/screens/log_workout_screen.dart';
import 'package:nomorex/features/workouts/screens/save_logged_workout_screen.dart';
import 'package:nomorex/features/workouts/utils/parsed_set.dart';
import 'package:nomorex/features/workouts/utils/set_result.dart';
import 'package:nomorex/shared/models/one_rep_max.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../personal_bests/fake_personal_bests.dart';

/// The one workout, in memory the way the database would keep it.
class _Store {
  final created = <String>[];
  final deleted = <String>[];
  final saves = <Map<String, Object?>>[];
  bool failSave = false;
  var _nextId = 0;
  String newId() => 's${_nextId++}';
  List<WorkoutExercise> exercises = [];

  Workout get workout => Workout(
    id: 'w1',
    userId: 'u1',
    title: 'Workout 13',
    date: DateTime(2026, 12, 30),
    updatedAt: DateTime(2026, 12, 30),
    workoutGroupId: 'g',
    exercises: exercises,
  );
}

class _Workouts extends WorkoutsNotifier {
  _Workouts(this.store);
  final _Store store;

  @override
  Future<List<Workout>> build() async => [];

  @override
  Future<String> createWorkout({String title = 'New Workout', String? notes, bool isPublic = false}) async {
    store.created.add(title);
    return 'w1';
  }

  @override
  Future<void> deleteNotStarted(String id) async => store.deleted.add(id);
}

class _Detail extends WorkoutDetailNotifier {
  _Detail(this.store);
  final _Store store;

  @override
  Future<Workout> build(String workoutId) async => store.workout;

  void _update(List<WorkoutExercise> exercises) {
    store.exercises = exercises;
    state = AsyncData(store.workout);
  }

  void _setsOf(String id, List<WorkoutSet> Function(List<WorkoutSet>) change) => _update([
    for (final e in store.exercises) e.id == id ? e.withSets(change(e.sets)) : e,
  ]);

  @override
  Future<void> addExercise(String exerciseId) async {
    // The first load has to land before this change, or it would undo it.
    await future;
    _update([
      ...store.exercises,
      WorkoutExercise(
        id: 'we_$exerciseId',
        workoutId: 'w1',
        exerciseId: exerciseId,
        exerciseName: exerciseId == 'squat' ? 'Back Squat' : 'Bench Press',
        position: store.exercises.length,
      ),
    ]);
  }

  WorkoutSet _set(String we, int position, Map<String, Object?> rx) => WorkoutSet.fromJson({
    ...rx,
    'id': store.newId(),
    'workout_exercise_id': we,
    'position': position,
  });

  @override
  Future<void> addAbsoluteSets(String workoutExerciseId, AbsoluteSetBatch batch) async => _setsOf(
    workoutExerciseId,
    (sets) => [
      ...sets,
      for (var i = 0; i < batch.sets; i++) _set(workoutExerciseId, sets.length + i, batch.prescription()),
    ],
  );

  // As the server does: the group's rows are replaced with new ones.
  @override
  Future<void> replaceSetGroup(List<String> setIds, int count, Map<String, Object?> prescription) async {
    final we = store.exercises.firstWhere((e) => e.sets.any((s) => s.id == setIds.first)).id;
    _setsOf(we, (sets) {
      final at = sets.indexWhere((s) => s.id == setIds.first);
      return [...sets.where((s) => !setIds.contains(s.id))]
        ..insertAll(at, [for (var i = 0; i < count; i++) _set(we, at + i, prescription)]);
    });
  }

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
    if (store.failSave) throw Exception('offline');
    store.saves.add({
      'startedAt': startedAt,
      'finishedAt': finishedAt,
      'title': title,
      'notes': notes,
      'sessionNotes': sessionNotes,
      'efforts': {for (final l in logged) if (l.containsKey('rpe')) l['set_id']: l['rpe']},
    });
  }
}

class _Exercises extends ExercisesNotifier {
  @override
  Future<List<Exercise>> build() async => const [
    Exercise(id: 'squat', name: 'Back Squat', isPredefined: true),
    Exercise(id: 'bench', name: 'Bench Press', isPredefined: true),
  ];
}

Future<_Store> _pump(
  WidgetTester tester, {
  FakePersonalBests? maxes,
  Map<String, OneRepMax> oneRepMaxes = const {},
  Size size = const Size(390, 1400),
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final store = _Store();
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, _) => const Scaffold(body: Text('start'))),
      GoRoute(path: AppConstants.routeWorkouts, builder: (_, _) => const Scaffold(body: Text('workouts-list'))),
      GoRoute(path: AppConstants.routeWorkoutLog, builder: (_, _) => const LogWorkoutScreen()),
      GoRoute(
        path: '/workouts/:id/log',
        builder: (_, s) => SaveLoggedWorkoutScreen(workoutId: s.pathParameters['id']!),
      ),
      GoRoute(path: '/workouts/:id/session', builder: (_, s) => Scaffold(body: Text('session ${s.pathParameters['id']}'))),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        workoutsProvider.overrideWith(() => _Workouts(store)),
        workoutDetailProvider('w1').overrideWith(() => _Detail(store)),
        nextWorkoutNameProvider.overrideWith((ref) async => 'Workout 13'),
        exercisesProvider.overrideWith(_Exercises.new),
        recentExerciseIdsProvider.overrideWith((ref) async => const []),
        lastFinishedSessionProvider.overrideWith((ref, args) async => null),
        usualLengthProvider.overrideWith((ref) async => null),
        repBestsProvider.overrideWith((ref, id) async => const []),
        personalBestsProvider.overrideWith(() => maxes ?? FakePersonalBests()),
        oneRepMaxProvider.overrideWith((ref) async => oneRepMaxes),
        oneRepMaxByNameProvider.overrideWith((ref) async => const <String, OneRepMax>{}),
        unitPreferenceProvider.overrideWithValue('kg'),
        oneRepMaxFormulaProvider.overrideWithValue(OneRepMaxFormula.brzycki),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  router.push(AppConstants.routeWorkoutLog);
  await tester.pumpAndSettle();
  return store;
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder _key(String key) => find.byKey(Key(key));

/// Picks an exercise, which opens its Add sets sheet.
Future<void> _pick(WidgetTester tester, String id) async {
  await _tap(tester, _key('log_workout_add_exercise'));
  await _tap(tester, find.byKey(ValueKey('exercise_picker_row_$id')).first);
}

Future<void> _increase(WidgetTester tester, String label, int times) async {
  for (var i = 0; i < times; i++) {
    await _tap(tester, find.bySemanticsLabel('Increase $label'));
  }
}

/// Adds 2 × 1 at [kg] from the open sheet, with [left] reps left when given.
Future<void> _addTwoSingles(WidgetTester tester, {required double kg, int? left}) async {
  await _increase(tester, 'Sets', 1);
  await _increase(tester, 'Weight (kg)', (kg / 2.5).round());
  if (left != null) await _tap(tester, _key('set_editor_effort_$left'));
  await _tap(tester, _key('set_editor_add'));
}

void main() {
  testWidgets('nothing is created before the first exercise, and leaving says nothing', (tester) async {
    final store = await _pump(tester);
    expect(find.text('What did you do?'), findsOneWidget);
    expect(_key('log_workout_next'), findsNothing);

    await _tap(tester, _key('log_workout_add_exercise'));
    expect(store.created, isEmpty);
    await tester.tap(find.byTooltip('Close').first);
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(store.created, isEmpty);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('picking an exercise creates the workout and opens Add sets for results, not a plan', (tester) async {
    // A 1RM would start a planned sheet on %1RM; a log starts on the weight.
    final store = await _pump(tester, oneRepMaxes: const {'squat': OneRepMax(kg: 150, isEstimated: false)});
    await _pick(tester, 'squat');

    expect(store.created, ['Workout 13']);
    expect(find.text('Add sets · Back Squat'), findsOneWidget);
    expect(find.bySemanticsLabel('Increase Weight (kg)'), findsOneWidget);
    expect(_key('set_editor_load_open'), findsNothing);
    expect(_key('set_editor_rep_range_switch'), findsNothing);
    expect(_key('set_editor_rpe_switch'), findsNothing);
    expect(_key('set_editor_score_switch'), findsNothing);
    expect(_key('set_editor_effort'), findsOneWidget);
    // The question can be taken back.
    await _tap(tester, _key('set_editor_effort_1'));
    expect(find.textContaining('last set RPE 9', findRichText: true), findsOneWidget);
    await _tap(tester, _key('set_editor_effort_clear'));
    expect(find.textContaining('last set RPE 9', findRichText: true), findsNothing);
  });

  testWidgets('effort goes on the last set only, and follows the group when it is edited', (tester) async {
    final store = await _pump(tester);
    await _pick(tester, 'squat');
    await _addTwoSingles(tester, kg: 5, left: 1);
    expect(find.textContaining('last set RPE 9', findRichText: true), findsOneWidget);

    // Adding a set replaces the group's rows; the answer moves to the new last.
    await _tap(tester, find.byKey(ValueKey('set_group_${store.exercises.single.sets.first.id}')));
    await _increase(tester, 'Sets', 1);
    await _tap(tester, _key('set_editor_add'));

    await _tap(tester, _key('log_workout_next'));
    await _tap(tester, _key('logged_save'));
    expect(store.exercises.single.sets, hasLength(3));
    expect(store.saves.single['efforts'], {store.exercises.single.sets.last.id: 9.0});
  });

  testWidgets('saving finishes now, an hour long with no history, and opens from the snackbar', (tester) async {
    final store = await _pump(tester);
    await _pick(tester, 'squat');
    await _addTwoSingles(tester, kg: 5);
    await _tap(tester, _key('log_workout_next'));

    expect(find.descendant(of: _key('logged_duration'), matching: find.text('1 h')), findsOneWidget);
    await tester.enterText(_key('logged_title'), 'Leg day');
    await tester.enterText(_key('logged_description'), 'Heavy singles');
    await tester.enterText(_key('logged_session_notes'), 'Felt good');
    await _tap(tester, _key('logged_save'));

    final save = store.saves.single;
    expect((save['title'], save['notes'], save['sessionNotes']), ('Leg day', 'Heavy singles', 'Felt good'));
    final finished = save['finishedAt']! as DateTime;
    expect(finished.difference(save['startedAt']! as DateTime), const Duration(hours: 1));
    expect(DateTime.now().difference(finished).inMinutes, lessThan(2));

    expect(find.text('workouts-list'), findsOneWidget);
    expect(find.byKey(const Key('log_workout_left')), findsNothing);
    await tester.tap(find.text('View'));
    await tester.pumpAndSettle();
    expect(find.text('session w1'), findsOneWidget);
  });

  testWidgets('going back to a set keeps what was typed and the day', (tester) async {
    await _pump(tester);
    await _pick(tester, 'squat');
    await _addTwoSingles(tester, kg: 5);
    await _tap(tester, _key('log_workout_next'));
    await tester.enterText(_key('logged_title'), 'Leg day');
    await _tap(tester, _key('logged_date'));
    await _tap(tester, find.text('Yesterday'));

    await _tap(tester, find.byKey(const ValueKey('logged_exercise_we_squat')));
    expect(find.text('Log a workout'), findsOneWidget);
    await _tap(tester, _key('log_workout_next'));

    expect(find.text('Leg day'), findsOneWidget);
    expect(find.descendant(of: _key('logged_date'), matching: find.text('Yesterday')), findsOneWidget);
  });

  testWidgets('a set over the PR is a PR, never "Did you get it?"', (tester) async {
    final maxes = FakePersonalBests([squatEntry('p1', 5, DateTime(2026, 11, 1))]);
    final store = await _pump(tester, maxes: maxes);
    await _pick(tester, 'squat');
    await _addTwoSingles(tester, kg: 10);
    await _tap(tester, _key('log_workout_next'));
    expect(find.textContaining('Did you get'), findsNothing);
    expect(find.textContaining('PR'), findsWidgets);

    await _tap(tester, _key('logged_date'));
    await _tap(tester, find.text('Yesterday'));
    await _tap(tester, _key('logged_save'));
    expect(maxes.added.single.weightKg, 10);
    expect(maxes.added.single.kind, MaxKind.record);
    // Dated the workout, not the day it was typed in.
    expect(maxes.added.single.date, store.saves.single['finishedAt']);
  });

  testWidgets('a failed save says so and keeps everything', (tester) async {
    final maxes = FakePersonalBests();
    final store = await _pump(tester, maxes: maxes);
    await _pick(tester, 'squat');
    await _addTwoSingles(tester, kg: 5);
    await _tap(tester, _key('log_workout_next'));
    await tester.enterText(_key('logged_title'), 'Leg day');

    store.failSave = true;
    await _tap(tester, _key('logged_save'));
    expect(_key('logged_save_error'), findsOneWidget);
    expect(find.text('Leg day'), findsOneWidget);
    // No PR without its workout.
    expect(maxes.added, isEmpty);

    store.failSave = false;
    await _tap(tester, _key('logged_save'));
    expect(store.saves.single['title'], 'Leg day');
  });

  testWidgets('leaving partway says where the workout is and offers Delete', (tester) async {
    final store = await _pump(tester);
    await _pick(tester, 'squat');
    await _addTwoSingles(tester, kg: 5);
    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.text('Workout 13 is in your list, not finished yet'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(store.deleted, ['w1']);
  });

  testWidgets('Next asks for sets first', (tester) async {
    await _pump(tester);
    await _pick(tester, 'squat');
    await _tap(tester, find.text('Cancel'));
    await _tap(tester, _key('log_workout_next'));
    expect(find.text('Add the sets you did first'), findsOneWidget);
    expect(_key('logged_save'), findsNothing);
  });

  for (final size in const [Size(320, 640), Size(700, 800), Size(1280, 800)]) {
    testWidgets('both pages fit at ${size.width.round()}px', (tester) async {
      await _pump(tester, size: size);
      await _pick(tester, 'squat');
      await _addTwoSingles(tester, kg: 5, left: 0);
      await _tap(tester, _key('log_workout_next'));
      expect(_key('logged_save'), findsOneWidget);
      await _tap(tester, _key('logged_duration'));
      expect(_key('logged_time_sheet'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
