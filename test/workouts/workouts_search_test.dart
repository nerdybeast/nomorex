import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nomorex/features/shell/nav_section.dart';
import 'package:nomorex/features/training/screens/training_screen.dart';
import 'package:go_router/go_router.dart';
import 'package:nomorex/core/constants/app_constants.dart';
import 'package:nomorex/features/workouts/models/workout.dart';
import 'package:nomorex/features/workouts/models/workout_exercise.dart';
import 'package:nomorex/features/workouts/providers/workouts_provider.dart';
import 'package:nomorex/features/workouts/screens/workouts_view.dart';
import 'package:nomorex/shared/widgets/dashboard_empty_state_card.dart';

class _StubWorkoutsNotifier extends WorkoutsNotifier {
  _StubWorkoutsNotifier(this._workouts);
  final List<Workout> _workouts;
  @override
  Future<List<Workout>> build() async => _workouts;
}

class _RecordingWorkoutsNotifier extends WorkoutsNotifier {
  _RecordingWorkoutsNotifier(this.onRefresh);
  final VoidCallback onRefresh;
  @override
  Future<List<Workout>> build() async => const [];
  @override
  Future<void> refresh() async => onRefresh();
}

class _RecordingArchivedWorkoutsNotifier extends ArchivedWorkoutsNotifier {
  _RecordingArchivedWorkoutsNotifier(this.onRefresh);
  final VoidCallback onRefresh;
  @override
  Future<List<Workout>> build() async => const [];
  @override
  Future<void> refresh() async => onRefresh();
}

void main() {
  testWidgets(
    'a workout card previews its exercises, counts them and shows its status',
    (tester) async {
      final workout = Workout(
        id: 'w1',
        userId: 'u1',
        title: 'Push Day',
        date: DateTime(2026, 7, 1),
        updatedAt: DateTime(2026, 7, 1),
        workoutGroupId: 'w1',
        status: 'in_progress',
        exercises: [
          for (var i = 0; i < 4; i++)
            WorkoutExercise(
              id: 'e$i',
              workoutId: 'w1',
              exerciseId: 'x$i',
              exerciseName: ['Bench', 'OHP', 'Dip', 'Fly'][i],
              position: i,
            ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            workoutsProvider.overrideWith(
              () => _StubWorkoutsNotifier([workout]),
            ),
          ],
          child: const MaterialApp(home: Scaffold(body: WorkoutsView())),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Bench · OHP · Dip  +1 more'), findsOneWidget);
      expect(find.text('4 exercises'), findsOneWidget);
      expect(find.text('In progress'), findsOneWidget);
    },
  );

  testWidgets('no workouts shows an empty-state card with a create button', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workoutsProvider.overrideWith(() => _StubWorkoutsNotifier(const [])),
        ],
        child: const MaterialApp(home: Scaffold(body: WorkoutsView())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(DashboardEmptyStateCard), findsOneWidget);
    expect(find.text('No workouts yet'), findsOneWidget);
    // Wide, New workout beside search is the one way to create.
    expect(find.byKey(const Key('workouts_new')), findsOneWidget);
    expect(find.byKey(const Key('workouts_start_build')), findsNothing);
    expect(find.byKey(const Key('workouts_start_community')), findsOneWidget);
  });

  testWidgets('New workout opens the new-workout route', (
    tester,
  ) async {
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const Scaffold(body: WorkoutsView())),
        GoRoute(
          path: AppConstants.routeWorkoutNew,
          builder: (_, _) => const Text('new-workout-screen'),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workoutsProvider.overrideWith(() => _StubWorkoutsNotifier(const [])),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('workouts_new')));
    await tester.pumpAndSettle();

    expect(find.text('new-workout-screen'), findsOneWidget);
  });

  testWidgets(
    'the list keeps the standard bottom padding on mobile, with nothing floating over it',
    (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final workouts = [
        Workout(
          id: 'w1',
          userId: 'u1',
          title: 'Push Day',
          date: DateTime(2026, 7, 1),
          updatedAt: DateTime(2026, 7, 1),
          workoutGroupId: 'w1',
        ),
      ];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            workoutsProvider.overrideWith(
              () => _StubWorkoutsNotifier(workouts),
            ),
          ],
          child: const MaterialApp(home: Scaffold(body: WorkoutsView())),
        ),
      );
      await tester.pumpAndSettle();

      final padding = tester
          .widget<ListView>(find.byType(ListView))
          .padding!
          .resolve(TextDirection.ltr);
      expect(padding.bottom, 16);
    },
  );

  testWidgets('search field filters the workouts list by title', (
    tester,
  ) async {
    final workouts = [
      Workout(
        id: 'w1',
        userId: 'u1',
        title: 'Push Day',
        date: DateTime(2026, 7, 1),
        updatedAt: DateTime(2026, 7, 1),
        workoutGroupId: 'w1',
      ),
      Workout(
        id: 'w2',
        userId: 'u1',
        title: 'Pull Day',
        date: DateTime(2026, 7, 2),
        updatedAt: DateTime(2026, 7, 2),
        workoutGroupId: 'w2',
      ),
      Workout(
        id: 'w3',
        userId: 'u1',
        title: 'Leg Day',
        date: DateTime(2026, 7, 3),
        updatedAt: DateTime(2026, 7, 3),
        workoutGroupId: 'w3',
      ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workoutsProvider.overrideWith(() => _StubWorkoutsNotifier(workouts)),
        ],
        child: const MaterialApp(home: Scaffold(body: WorkoutsView())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Push Day'), findsOneWidget);
    expect(find.text('Pull Day'), findsOneWidget);
    expect(find.text('Leg Day'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Push');
    await tester.pumpAndSettle();

    expect(find.text('Push Day'), findsOneWidget);
    expect(find.text('Pull Day'), findsNothing);
    expect(find.text('Leg Day'), findsNothing);
  });

  testWidgets('search with no matches shows an empty-state message', (
    tester,
  ) async {
    final workouts = [
      Workout(
        id: 'w1',
        userId: 'u1',
        title: 'Push Day',
        date: DateTime(2026, 7, 1),
        updatedAt: DateTime(2026, 7, 1),
        workoutGroupId: 'w1',
      ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workoutsProvider.overrideWith(() => _StubWorkoutsNotifier(workouts)),
        ],
        child: const MaterialApp(home: Scaffold(body: WorkoutsView())),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle();

    expect(find.text('No workouts match "zzz".'), findsOneWidget);
  });

  testWidgets('tapping the refresh icon refreshes the active and archived lists', (
    tester,
  ) async {
    var refreshed = false;
    var archivedRefreshed = false;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workoutsProvider.overrideWith(
            () => _RecordingWorkoutsNotifier(() => refreshed = true),
          ),
          archivedWorkoutsProvider.overrideWith(
            () => _RecordingArchivedWorkoutsNotifier(() => archivedRefreshed = true),
          ),
        ],
        child: const MaterialApp(home: TrainingScreen(view: TrainingView.workouts)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pumpAndSettle();

    expect(refreshed, isTrue);
    expect(archivedRefreshed, isTrue);
  });

  testWidgets(
    'tapping the history icon navigates to the unfiltered history route',
    (tester) async {
      final router = GoRouter(
        initialLocation: '/workouts',
        routes: [
          GoRoute(path: '/workouts', builder: (_, _) => const TrainingScreen(view: TrainingView.workouts)),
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
            workoutsProvider.overrideWith(
              () => _StubWorkoutsNotifier(const []),
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.history));
      await tester.pumpAndSettle();

      expect(find.text('history:null'), findsOneWidget);
    },
  );
}
