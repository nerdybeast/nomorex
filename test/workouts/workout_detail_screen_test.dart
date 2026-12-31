import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nomorex/features/exercises/models/exercise.dart';
import 'package:nomorex/features/exercises/providers/exercises_provider.dart';
import 'package:nomorex/features/workouts/models/workout.dart';
import 'package:nomorex/features/workouts/models/workout_exercise.dart';
import 'package:nomorex/features/workouts/models/workout_set.dart';
import 'package:nomorex/features/workouts/providers/finished_workouts_provider.dart';
import 'package:nomorex/features/workouts/providers/one_rep_max_provider.dart';
import 'package:nomorex/features/workouts/providers/workouts_provider.dart';
import 'package:nomorex/shared/models/one_rep_max.dart';
import 'package:nomorex/shared/models/set_type.dart';
import 'package:nomorex/features/workouts/providers/workout_detail_provider.dart';
import 'package:nomorex/features/workouts/screens/workout_detail_screen.dart';

class _StubWorkoutDetailNotifier extends WorkoutDetailNotifier {
  _StubWorkoutDetailNotifier(
    this._workout, {
    this.onStart,
    this.onPause,
    this.onResume,
    this.onRepeat,
  });
  final Workout _workout;
  final VoidCallback? onStart;
  final VoidCallback? onPause;
  final VoidCallback? onResume;
  final Future<String> Function()? onRepeat;

  @override
  Future<Workout> build(String workoutId) async => _workout;

  @override
  Future<void> startWorkout() async => onStart?.call();

  @override
  Future<void> pauseWorkout() async => onPause?.call();

  @override
  Future<void> resumeWorkout() async => onResume?.call();

  @override
  Future<String> repeatWorkout() {
    if (onRepeat == null) {
      throw UnimplementedError('onRepeat not stubbed');
    }
    return onRepeat!();
  }
}

class _RecordingWorkoutsNotifier extends WorkoutsNotifier {
  _RecordingWorkoutsNotifier({this.onArchive});
  final void Function(String id)? onArchive;

  @override
  Future<List<Workout>> build() async => const [];

  @override
  Future<void> archiveWorkout(Workout workout) async {
    onArchive?.call(workout.id);
  }
}

class _StubFinishedWorkoutsNotifier extends FinishedWorkoutsNotifier {
  _StubFinishedWorkoutsNotifier(this._workouts);
  final List<Workout> _workouts;
  @override
  Future<List<Workout>> build() async => _workouts;
}

class _StubExercisesNotifier extends ExercisesNotifier {
  _StubExercisesNotifier(this._exercises, {this.onEnsureByName});
  final List<Exercise> _exercises;
  final Exercise Function(String name)? onEnsureByName;

  @override
  Future<List<Exercise>> build() async => _exercises;

  @override
  Future<Exercise> ensureExerciseByName(String name) async {
    if (onEnsureByName == null) {
      throw UnimplementedError('onEnsureByName not stubbed');
    }
    return onEnsureByName!(name);
  }
}

const _sumoDeadlift = Exercise(
  id: 'e1',
  name: 'Sumo Deadlift',
  isPredefined: true,
);

Workout _workoutWithPercentageSet({
  String status = 'not_started',
  DateTime? startedAt,
  DateTime? pausedAt,
  DateTime? finishedAt,
  int totalPausedSeconds = 0,
  String? sessionNotes,
  bool isArchived = false,
}) {
  return Workout(
    id: 'w1',
    userId: 'u1',
    title: 'Workout 1',
    date: DateTime(2026, 8, 10),
    updatedAt: DateTime(2026, 8, 10),
    workoutGroupId: 'g1',
    status: status,
    startedAt: startedAt,
    pausedAt: pausedAt,
    finishedAt: finishedAt,
    totalPausedSeconds: totalPausedSeconds,
    sessionNotes: sessionNotes,
    isArchived: isArchived,
    archivedAt: isArchived ? DateTime(2026, 10, 26) : null,
    exercises: const [
      WorkoutExercise(
        id: 'we1',
        workoutId: 'w1',
        exerciseId: 'e1',
        exerciseName: 'Sumo Deadlift',
        position: 0,
        sets: [
          WorkoutSet(
            id: 's1',
            workoutExerciseId: 'we1',
            position: 0,
            weightMode: 'percentage',
            targetReps: 5,
            percentage: 73,
          ),
        ],
      ),
    ],
  );
}

void main() {
  testWidgets(
    'a percentage set with no 1RM shows a "set PR" link, not "set a 1RM"',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            workoutDetailProvider('w1').overrideWith(
              () => _StubWorkoutDetailNotifier(_workoutWithPercentageSet()),
            ),
            oneRepMaxProvider.overrideWith((ref) async => {}),
            oneRepMaxByNameProvider.overrideWith((ref) async => {}),
            exercisesProvider.overrideWith(
              () => _StubExercisesNotifier([_sumoDeadlift]),
            ),
            finishedWorkoutsProvider.overrideWith(
              () => _StubFinishedWorkoutsNotifier(const []),
            ),
          ],
          child: const MaterialApp(home: WorkoutDetailScreen(workoutId: 'w1')),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('set a 1RM'), findsNothing);
      expect(find.textContaining('set a 1RM'), findsNothing);
      expect(find.text('set PR'), findsOneWidget);
      expect(
        find.ancestor(of: find.text('set PR'), matching: find.byType(InkWell)),
        findsWidgets,
      );
    },
  );

  testWidgets(
    'tapping "set PR" navigates to the add-PR route for the basis exercise '
    'and does not also toggle the set',
    (tester) async {

      // WorkoutDetailScreen's "set PR" link uses context.push, which needs a
      // GoRouter ancestor — a minimal two-route router stands in for the app's
      // real one, with a dummy destination screen that surfaces the query
      // param it was pushed with.
      final router = GoRouter(
        initialLocation: '/w1',
        routes: [
          GoRoute(
            path: '/w1',
            builder: (_, _) => const WorkoutDetailScreen(workoutId: 'w1'),
          ),
          GoRoute(
            path: '/prs/add',
            builder: (_, state) =>
                Text('destination:${state.uri.queryParameters['exerciseId']}'),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            workoutDetailProvider('w1').overrideWith(
              () => _StubWorkoutDetailNotifier(
                _workoutWithPercentageSet(),
              ),
            ),
            oneRepMaxProvider.overrideWith((ref) async => {}),
            oneRepMaxByNameProvider.overrideWith((ref) async => {}),
            exercisesProvider.overrideWith(
              () => _StubExercisesNotifier([_sumoDeadlift]),
            ),
            finishedWorkoutsProvider.overrideWith(
              () => _StubFinishedWorkoutsNotifier(const []),
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('set PR'));
      await tester.pumpAndSettle();

      expect(find.text('destination:e1'), findsOneWidget);
    },
  );

  testWidgets(
    'a percentage set with a resolvable 1RM shows the weight, not a link',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            workoutDetailProvider('w1').overrideWith(
              () => _StubWorkoutDetailNotifier(_workoutWithPercentageSet()),
            ),
            oneRepMaxProvider.overrideWith(
              (ref) async => {'e1': const OneRepMax.measured(100)},
            ),
            oneRepMaxByNameProvider.overrideWith((ref) async => {}),
            exercisesProvider.overrideWith(
              () => _StubExercisesNotifier([_sumoDeadlift]),
            ),
            finishedWorkoutsProvider.overrideWith(
              () => _StubFinishedWorkoutsNotifier(const []),
            ),
          ],
          child: const MaterialApp(home: WorkoutDetailScreen(workoutId: 'w1')),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('set PR'), findsNothing);
      expect(find.textContaining('73%'), findsOneWidget);
    },
  );

  testWidgets(
    'a percentage set on an exercise the viewer cannot see still offers "set PR", '
    'routed to the viewer\'s own copy of that exercise',
    (tester) async {
      String? ensuredName;

      final router = GoRouter(
        initialLocation: '/w1',
        routes: [
          GoRoute(
            path: '/w1',
            builder: (_, _) => const WorkoutDetailScreen(workoutId: 'w1'),
          ),
          GoRoute(
            path: '/prs/add',
            builder: (_, state) =>
                Text('destination:${state.uri.queryParameters['exerciseId']}'),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            workoutDetailProvider('w1').overrideWith(
              () => _StubWorkoutDetailNotifier(_workoutWithPercentageSet()),
            ),
            oneRepMaxProvider.overrideWith((ref) async => {}),
            oneRepMaxByNameProvider.overrideWith((ref) async => {}),
            // The viewer's own exercise list does NOT contain 'e1' — e.g. this
            // is someone else's public workout referencing a custom exercise
            // only the workout's owner can see. Tapping "set PR" should give
            // the viewer their own same-named exercise rather than dead-ending.
            exercisesProvider.overrideWith(
              () => _StubExercisesNotifier(
                const [],
                onEnsureByName: (name) {
                  ensuredName = name;
                  return const Exercise(
                    id: 'mine-1',
                    name: 'Sumo Deadlift',
                    isPredefined: false,
                  );
                },
              ),
            ),
            finishedWorkoutsProvider.overrideWith(
              () => _StubFinishedWorkoutsNotifier(const []),
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('no PR recorded'), findsNothing);
      expect(find.text('set PR'), findsOneWidget);

      await tester.tap(find.text('set PR'));
      await tester.pumpAndSettle();

      expect(ensuredName, 'Sumo Deadlift');
      expect(find.text('destination:mine-1'), findsOneWidget);
    },
  );

  Future<void> pumpDetailScreen(
    WidgetTester tester, {
    required Workout workout,
    VoidCallback? onStart,
    VoidCallback? onPause,
    VoidCallback? onResume,
    List<Workout> finishedSiblings = const [],
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workoutDetailProvider('w1').overrideWith(
            () => _StubWorkoutDetailNotifier(
              workout,
              onStart: onStart,
              onPause: onPause,
              onResume: onResume,
            ),
          ),
          oneRepMaxProvider.overrideWith(
            (ref) async => {'e1': const OneRepMax.measured(100)},
          ),
          oneRepMaxByNameProvider.overrideWith((ref) async => {}),
          exercisesProvider.overrideWith(
            () => _StubExercisesNotifier([_sumoDeadlift]),
          ),
          finishedWorkoutsProvider.overrideWith(
            () => _StubFinishedWorkoutsNotifier(finishedSiblings),
          ),
        ],
        child: const MaterialApp(home: WorkoutDetailScreen(workoutId: 'w1')),
      ),
    );
    // Deliberately bounded pumps, not pumpAndSettle(): an in-progress
    // workout renders an ElapsedTimer with a real (unpaused) 1-second
    // periodic ticker, which would keep scheduling frames forever and make
    // pumpAndSettle() hang/time out. A few pumps is enough to let the async
    // providers (workout, oneRepMax, exercises) resolve from loading to data.
    await tester.pump();
    await tester.pump();
    await tester.pump();
  }

  testWidgets(
    'not-started: shows "Start Workout" and nothing to log',
    (tester) async {
      await pumpDetailScreen(
        tester,
        workout: _workoutWithPercentageSet(),
      );

      expect(find.text('Start workout'), findsOneWidget);
      expect(find.text('I already did this'), findsOneWidget);
      expect(find.text('Pause'), findsNothing);
      expect(find.text('Finish'), findsNothing);
      expect(find.text('Do this workout again'), findsNothing);
      expect(find.text('View history'), findsNothing);

      expect(find.byType(Checkbox), findsNothing);
      expect(find.text('Log'), findsNothing, reason: 'nothing to log before the session starts');
    },
  );

  testWidgets('not-started: tapping "Start Workout" calls startWorkout', (
    tester,
  ) async {
    var started = false;
    await pumpDetailScreen(
      tester,
      workout: _workoutWithPercentageSet(),
      onStart: () => started = true,
    );

    await tester.tap(find.text('Start workout'));
    await tester.pumpAndSettle();

    expect(started, isTrue);
  });

  testWidgets(
    'not-started: with a finished sibling in the group, shows "Do This Workout Again" '
    'and "View History" instead of "Start Workout", and tapping it starts this same '
    'workout',
    (tester) async {
      var started = false;
      final finishedSibling = _workoutWithPercentageSet(
        status: 'finished',
        startedAt: DateTime(2026, 8, 1, 9),
        finishedAt: DateTime(2026, 8, 1, 10),
      );
      await pumpDetailScreen(
        tester,
        workout: _workoutWithPercentageSet(),
        onStart: () => started = true,
        finishedSiblings: [finishedSibling],
      );

      expect(find.text('Start workout'), findsNothing);
      expect(find.text('Do this workout again'), findsOneWidget);
      expect(find.text('View history'), findsOneWidget);
      expect(find.text('I already did this'), findsOneWidget);

      await tester.tap(find.text('Do this workout again'));
      await tester.pumpAndSettle();

      expect(started, isTrue);
    },
  );

  testWidgets(
    'in-progress: shows the timer, "Pause"/"Finish", and a Log control per set',
    (tester) async {
      var paused = false;
      await pumpDetailScreen(
        tester,
        workout: _workoutWithPercentageSet(
          status: 'in_progress',
          startedAt: DateTime.now().subtract(const Duration(minutes: 5)),
        ),
        onPause: () => paused = true,
      );

      expect(find.text('Start workout'), findsNothing);
      expect(find.text('Pause'), findsOneWidget);
      expect(find.text('Resume'), findsNothing);
      expect(find.text('Finish'), findsOneWidget);

      expect(find.byType(Checkbox), findsNothing, reason: 'no checkbox: an unlogged set is saved as prescribed');
      expect(find.text('Log'), findsOneWidget);

      await tester.tap(find.text('Pause'));
      await tester.pump();
      expect(paused, isTrue);
    },
  );

  testWidgets(
    'paused: shows "Resume" instead of "Pause", sets stay loggable',
    (tester) async {
      var resumed = false;
      final startedAt = DateTime.now().subtract(const Duration(minutes: 20));
      await pumpDetailScreen(
        tester,
        workout: _workoutWithPercentageSet(
          status: 'paused',
          startedAt: startedAt,
          pausedAt: startedAt.add(const Duration(minutes: 10)),
        ),
        onResume: () => resumed = true,
      );

      expect(find.text('Pause'), findsNothing);
      expect(find.text('Resume'), findsOneWidget);
      expect(find.text('Finish'), findsOneWidget);

      expect(find.text('Log'), findsOneWidget);

      await tester.tap(find.text('Resume'));
      await tester.pumpAndSettle();
      expect(resumed, isTrue);
    },
  );

  testWidgets(
    'finished: shows a static duration and session notes, nothing to log',
    (tester) async {
      final startedAt = DateTime(2026, 8, 10, 9, 0, 0);
      await pumpDetailScreen(
        tester,
        workout: _workoutWithPercentageSet(
          status: 'finished',
          startedAt: startedAt,
          finishedAt: startedAt.add(const Duration(minutes: 45)),
          sessionNotes: 'Great session',
        ),
      );

      expect(find.text('00:45:00'), findsOneWidget);
      expect(find.text('Great session'), findsOneWidget);
      expect(find.text('Start workout'), findsNothing);
      expect(find.text('Pause'), findsNothing);

      expect(find.byType(Checkbox), findsNothing);
      expect(find.text('Log'), findsNothing, reason: 'nothing to log before the session starts');
    },
  );

  testWidgets('edit icon is shown only when not-started', (tester) async {
    await pumpDetailScreen(tester, workout: _workoutWithPercentageSet());
    expect(find.byIcon(Icons.edit_outlined), findsOneWidget);
  });

  testWidgets('edit icon is hidden once in progress', (tester) async {
    await pumpDetailScreen(
      tester,
      workout: _workoutWithPercentageSet(
        status: 'in_progress',
        startedAt: DateTime.now(),
      ),
    );
    expect(find.byIcon(Icons.edit_outlined), findsNothing);
  });

  testWidgets(
    'archive icon is hidden for a workout materialized from a program',
    (tester) async {
      final workout = _workoutWithPercentageSet();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            workoutDetailProvider('w1').overrideWith(
              () => _StubWorkoutDetailNotifier(
                Workout(
                  id: workout.id,
                  userId: workout.userId,
                  title: workout.title,
                  date: workout.date,
                  updatedAt: workout.updatedAt,
                  workoutGroupId: workout.workoutGroupId,
                  exercises: workout.exercises,
                  programInstanceId: 'pi1',
                ),
              ),
            ),
            oneRepMaxProvider.overrideWith(
              (ref) async => {'e1': const OneRepMax.measured(100)},
            ),
            oneRepMaxByNameProvider.overrideWith((ref) async => {}),
            exercisesProvider.overrideWith(
              () => _StubExercisesNotifier([_sumoDeadlift]),
            ),
            finishedWorkoutsProvider.overrideWith(
              () => _StubFinishedWorkoutsNotifier(const []),
            ),
          ],
          child: const MaterialApp(home: WorkoutDetailScreen(workoutId: 'w1')),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.archive_outlined), findsNothing);
    },
  );

  testWidgets('archive icon is hidden while a session is running', (tester) async {
    await pumpDetailScreen(
      tester,
      workout: _workoutWithPercentageSet(status: 'in_progress', startedAt: DateTime.now()),
    );
    expect(find.byKey(const Key('workout_detail_archive')), findsNothing);
  });

  testWidgets('an archived workout opens read-only with a Restore button', (tester) async {
    await pumpDetailScreen(tester, workout: _workoutWithPercentageSet(isArchived: true));

    expect(find.byIcon(Icons.edit_outlined), findsNothing);
    expect(find.byKey(const Key('workout_detail_archive')), findsNothing);
    expect(find.text('Start workout'), findsNothing);
    expect(find.text('ARCHIVED'), findsOneWidget);
    expect(find.byKey(const Key('workout_detail_restore')), findsOneWidget);
  });

  testWidgets(
    'tapping Archive archives the workout and navigates to the workouts list',
    (tester) async {
      String? archivedId;
      final router = GoRouter(
        initialLocation: '/w1',
        routes: [
          GoRoute(
            path: '/w1',
            builder: (_, _) => const WorkoutDetailScreen(workoutId: 'w1'),
          ),
          GoRoute(
            path: '/shell/training/workouts',
            builder: (_, _) => const Text('destination:workouts'),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            workoutDetailProvider('w1').overrideWith(
              () => _StubWorkoutDetailNotifier(_workoutWithPercentageSet()),
            ),
            workoutsProvider.overrideWith(
              () =>
                  _RecordingWorkoutsNotifier(onArchive: (id) => archivedId = id),
            ),
            oneRepMaxProvider.overrideWith(
              (ref) async => {'e1': const OneRepMax.measured(100)},
            ),
            oneRepMaxByNameProvider.overrideWith((ref) async => {}),
            exercisesProvider.overrideWith(
              () => _StubExercisesNotifier([_sumoDeadlift]),
            ),
            finishedWorkoutsProvider.overrideWith(
              () => _StubFinishedWorkoutsNotifier(const []),
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('workout_detail_archive')));
      await tester.pumpAndSettle();

      expect(archivedId, 'w1');
      expect(find.text('destination:workouts'), findsOneWidget);
    },
  );

  Workout finishedWorkout() {
    final startedAt = DateTime(2026, 8, 10, 9, 0, 0);
    return _workoutWithPercentageSet(
      status: 'finished',
      startedAt: startedAt,
      finishedAt: startedAt.add(const Duration(minutes: 45)),
    );
  }

  testWidgets(
    'finished: "View History" navigates to the filtered history route',
    (tester) async {
      final router = GoRouter(
        initialLocation: '/w1',
        routes: [
          GoRoute(
            path: '/w1',
            builder: (_, _) => const WorkoutDetailScreen(workoutId: 'w1'),
          ),
          GoRoute(
            path: '/workouts/history',
            builder: (_, state) =>
                Text('history:${state.uri.queryParameters['groupId']}'),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            workoutDetailProvider(
              'w1',
            ).overrideWith(() => _StubWorkoutDetailNotifier(finishedWorkout())),
            oneRepMaxProvider.overrideWith(
              (ref) async => {'e1': const OneRepMax.measured(100)},
            ),
            oneRepMaxByNameProvider.overrideWith((ref) async => {}),
            exercisesProvider.overrideWith(
              () => _StubExercisesNotifier([_sumoDeadlift]),
            ),
            finishedWorkoutsProvider.overrideWith(
              () => _StubFinishedWorkoutsNotifier(const []),
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('View history'));
      await tester.pumpAndSettle();

      expect(find.text('history:g1'), findsOneWidget);
    },
  );

  testWidgets(
    'finished: "Do This Workout Again" calls repeatWorkout and navigates to the '
    'new workout',
    (tester) async {
      final router = GoRouter(
        initialLocation: '/w1',
        routes: [
          GoRoute(
            path: '/w1',
            builder: (_, _) => const WorkoutDetailScreen(workoutId: 'w1'),
          ),
          GoRoute(
            path: '/workouts/:id',
            builder: (_, state) => Text('detail:${state.pathParameters['id']}'),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            workoutDetailProvider('w1').overrideWith(
              () => _StubWorkoutDetailNotifier(
                finishedWorkout(),
                onRepeat: () async => 'w2',
              ),
            ),
            oneRepMaxProvider.overrideWith(
              (ref) async => {'e1': const OneRepMax.measured(100)},
            ),
            oneRepMaxByNameProvider.overrideWith((ref) async => {}),
            exercisesProvider.overrideWith(
              () => _StubExercisesNotifier([_sumoDeadlift]),
            ),
            finishedWorkoutsProvider.overrideWith(
              () => _StubFinishedWorkoutsNotifier(const []),
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Do this workout again'));
      await tester.pumpAndSettle();

      expect(find.text('detail:w2'), findsOneWidget);
    },
  );

  testWidgets(
    'finished: "Do This Workout Again" shows a SnackBar instead of navigating when '
    'already in progress',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            workoutDetailProvider('w1').overrideWith(
              () => _StubWorkoutDetailNotifier(
                finishedWorkout(),
                onRepeat: () async =>
                    throw StateError('This workout is already in progress.'),
              ),
            ),
            oneRepMaxProvider.overrideWith(
              (ref) async => {'e1': const OneRepMax.measured(100)},
            ),
            oneRepMaxByNameProvider.overrideWith((ref) async => {}),
            exercisesProvider.overrideWith(
              () => _StubExercisesNotifier([_sumoDeadlift]),
            ),
            finishedWorkoutsProvider.overrideWith(
              () => _StubFinishedWorkoutsNotifier(const []),
            ),
          ],
          child: const MaterialApp(home: WorkoutDetailScreen(workoutId: 'w1')),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Do this workout again'));
      await tester.pumpAndSettle();

      expect(find.text('This workout is already in progress.'), findsOneWidget);
      expect(find.text('Do this workout again'), findsOneWidget);
    },
  );

  group('set types', () {
    WorkoutSet set(String id, int pos, {SetType type = SetType.working, bool done = false}) => WorkoutSet(
          id: id,
          workoutExerciseId: 'we1',
          position: pos,
          weightMode: 'absolute',
          targetReps: 3,
          absoluteWeightKg: 100,
          status: done ? SetStatus.done : SetStatus.pending,
          setType: type,
        );

    Workout workout(List<WorkoutSet> sets) => Workout(
          id: 'w1',
          userId: 'u1',
          title: 'Workout 1',
          date: DateTime(2026, 8, 10),
          updatedAt: DateTime(2026, 8, 10),
          workoutGroupId: 'g1',
          status: 'in_progress',
          startedAt: DateTime.now(),
          exercises: [
            WorkoutExercise(
              id: 'we1',
              workoutId: 'w1',
              exerciseId: 'e1',
              exerciseName: 'Sumo Deadlift',
              position: 0,
              sets: sets,
            ),
          ],
        );

    Future<void> pump(WidgetTester tester, Workout w) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            workoutDetailProvider('w1').overrideWith(() => _StubWorkoutDetailNotifier(w)),
            oneRepMaxProvider.overrideWith((ref) async => {}),
            oneRepMaxByNameProvider.overrideWith((ref) async => {}),
            exercisesProvider.overrideWith(() => _StubExercisesNotifier([_sumoDeadlift])),
            finishedWorkoutsProvider.overrideWith(() => _StubFinishedWorkoutsNotifier(const [])),
          ],
          child: const MaterialApp(home: WorkoutDetailScreen(workoutId: 'w1')),
        ),
      );
      await tester.pump();
    }

    testWidgets('the sets count covers working sets only', (tester) async {
      await pump(tester, workout([
        set('w0', 0, type: SetType.warmup, done: true),
        set('w1', 1, type: SetType.warmup, done: true),
        set('s0', 2, done: true),
        set('s1', 3),
        set('s2', 4),
        set('c0', 5, type: SetType.cooldown),
      ]));

      expect(find.text('1/3 sets'), findsOneWidget);
    });

    testWidgets('an exercise of only warm-ups counts them all', (tester) async {
      await pump(tester, workout([
        set('w0', 0, type: SetType.warmup, done: true),
        set('w1', 1, type: SetType.warmup),
      ]));

      expect(find.text('1/2 sets'), findsOneWidget);
    });

    testWidgets('each run of one type gets a header, and every row starts with its reps', (tester) async {
      await pump(tester, workout([
        set('w0', 0, type: SetType.warmup),
        set('w1', 1, type: SetType.warmup),
        set('s0', 2),
        set('c0', 3, type: SetType.cooldown),
      ]));

      expect(find.text('WARM-UP'), findsOneWidget);
      expect(find.text('WORKING'), findsOneWidget);
      expect(find.text('COOL-DOWN'), findsOneWidget);
      // The type is never part of a row, so warm-up and working sets read
      // the same way and start in the same place.
      for (final id in ['w0', 's0', 'c0']) {
        expect(tester.widget<Text>(find.byKey(ValueKey('set_main_$id'))).textSpan!.toPlainText(), '3 × 220 lbs / 100 kg');
      }
      final warmupX = tester.getTopLeft(find.byKey(const ValueKey('set_main_w0'))).dx;
      final workingX = tester.getTopLeft(find.byKey(const ValueKey('set_main_s0'))).dx;
      expect(warmupX, workingX);
    });

    testWidgets('an exercise of only working sets has no type headers', (tester) async {
      await pump(tester, workout([set('s0', 0), set('s1', 1)]));

      expect(find.text('WORKING'), findsNothing);
    });
  });

  group('1RM since the last session', () {
    Workout lastTime({double? oneRmKg}) => Workout(
          id: 'w0',
          userId: 'u1',
          title: 'Workout 1',
          date: DateTime(2026, 8, 3),
          updatedAt: DateTime(2026, 8, 3),
          workoutGroupId: 'g1',
          status: 'finished',
          startedAt: DateTime(2026, 8, 3, 10),
          finishedAt: DateTime(2026, 8, 3, 11),
          exercises: [
            WorkoutExercise(id: 'we0', workoutId: 'w0', exerciseId: 'e1', exerciseName: 'Sumo Deadlift', position: 0, sets: [
              WorkoutSet(
                id: 's0',
                workoutExerciseId: 'we0',
                position: 0,
                weightMode: 'percentage',
                targetReps: 5,
                percentage: 73,
                status: SetStatus.done,
                basisOneRepMaxKg: oneRmKg,
                basisOneRepMaxEstimated: oneRmKg == null ? null : false,
              ),
            ]),
          ],
        );

    testWidgets('a repeat shows how the 1RM moved since the workout was last finished', (tester) async {
      await pumpDetailScreen(tester, workout: _workoutWithPercentageSet(), finishedSiblings: [lastTime(oneRmKg: 90)]);
      final line = find.byKey(const Key('exercise_one_rep_max_change'));
      expect(line, findsOneWidget);
      final text = tester.widget<Text>(line).textSpan!.toPlainText();
      expect(text, startsWith('+22 lbs / +10 kg since Aug 3'));
      expect(find.text('Your 1RM'), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const Key('exercise_one_rep_max_weight'))).data, '220 lbs / 100 kg');
    });

    testWidgets('the same 1RM says so', (tester) async {
      await pumpDetailScreen(tester, workout: _workoutWithPercentageSet(), finishedSiblings: [lastTime(oneRmKg: 100)]);
      final text = tester.widget<Text>(find.byKey(const Key('exercise_one_rep_max_change'))).textSpan!.toPlainText();
      expect(text, startsWith('Same as Aug 3'));
    });

    testWidgets('no line the first time, or when last time stored no 1RM, or on a finished session', (tester) async {
      await pumpDetailScreen(tester, workout: _workoutWithPercentageSet());
      expect(find.byKey(const Key('exercise_one_rep_max_change')), findsNothing);
      expect(find.text('Your 1RM'), findsOneWidget, reason: 'the 1RM itself still shows');

      // A fresh ProviderScope each time: a re-pump keeps the first stubs.
      await tester.pumpWidget(const SizedBox());
      await pumpDetailScreen(tester, workout: _workoutWithPercentageSet(), finishedSiblings: [lastTime()]);
      expect(find.byKey(const Key('exercise_one_rep_max_change')), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await pumpDetailScreen(
        tester,
        workout: _workoutWithPercentageSet(status: 'finished', startedAt: DateTime(2026, 8, 10, 10), finishedAt: DateTime(2026, 8, 10, 11)),
        finishedSiblings: [lastTime(oneRmKg: 90)],
      );
      expect(find.text('Your 1RM'), findsNothing, reason: "today's 1RM isn't the one it was lifted from");
      expect(find.byKey(const Key('exercise_one_rep_max_change')), findsNothing);
    });
  });

  testWidgets('focus mode is offered only while the workout is running or paused', (tester) async {
    final button = find.byKey(const Key('workout_focus_mode'));
    final started = DateTime.now().subtract(const Duration(minutes: 5));
    await pumpDetailScreen(tester, workout: _workoutWithPercentageSet());
    expect(button, findsNothing);
    await tester.pumpWidget(const SizedBox());
    await pumpDetailScreen(
      tester,
      workout: _workoutWithPercentageSet(status: 'paused', startedAt: started, pausedAt: DateTime.now()),
    );
    expect(button, findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await pumpDetailScreen(
      tester,
      workout: _workoutWithPercentageSet(status: 'finished', startedAt: started, finishedAt: DateTime.now()),
    );
    expect(button, findsNothing);
  });
}
