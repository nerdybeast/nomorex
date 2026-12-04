import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nomorex/features/profile/providers/profile_provider.dart';
import 'package:nomorex/features/workouts/models/workout.dart';
import 'package:nomorex/features/workouts/models/workout_exercise.dart';
import 'package:nomorex/features/workouts/models/workout_set.dart';
import 'package:nomorex/features/workouts/providers/one_rep_max_provider.dart';
import 'package:nomorex/shared/models/one_rep_max.dart';
import 'package:nomorex/features/workouts/providers/workout_detail_provider.dart';
import 'package:nomorex/features/workouts/screens/finish_workout_screen.dart';
import 'package:nomorex/features/workouts/utils/set_result.dart';

class _StubWorkoutDetailNotifier extends WorkoutDetailNotifier {
  _StubWorkoutDetailNotifier(this._workout, {this.onFinish, this.onDiscard, this.onResolved});
  Workout _workout;
  final void Function(String? sessionNotes)? onFinish;
  final void Function(Map<String, ResolvedLoad> resolved)? onResolved;
  final VoidCallback? onDiscard;

  @override
  Future<Workout> build(String workoutId) async => _workout;

  @override
  Future<void> finishWorkout({String? sessionNotes, Map<String, ResolvedLoad> resolved = const {}}) async {
    onResolved?.call(resolved);
    onFinish?.call(sessionNotes);
  }

  // Mirrors discard_workout_session's real effect (status back to
  // not_started, startedAt/pausedAt cleared) and invalidates/refetches like
  // the real notifier's _refresh() — so this stub actually exercises the
  // screen rebuilding, still mounted, with the now-null startedAt right
  // before navigation, the same way the real notifier does.
  @override
  Future<void> discardSession() async {
    onDiscard?.call();
    _workout = Workout(
      id: _workout.id,
      userId: _workout.userId,
      title: _workout.title,
      date: _workout.date,
      updatedAt: _workout.updatedAt,
      workoutGroupId: _workout.workoutGroupId,
      status: 'not_started',
    );
    ref.invalidateSelf();
    await future;
  }
}

/// No network: a 100 kg Back Squat 1RM, kg display.
final _baseOverrides = [
  oneRepMaxProvider.overrideWith((ref) async => {'e1': const OneRepMax.measured(100)}),
  oneRepMaxByNameProvider.overrideWith((ref) async => const <String, OneRepMax>{}),
  unitPreferenceProvider.overrideWithValue('kg'),
];

Workout _pausedWorkout({String? sessionNotes, List<WorkoutSet> sets = const []}) {
  final startedAt = DateTime(2026, 8, 11, 10, 0, 0);
  return Workout(
    id: 'w1',
    userId: 'u1',
    title: 'Workout 1',
    date: DateTime(2026, 8, 11),
    updatedAt: DateTime(2026, 8, 11),
    workoutGroupId: 'g1',
    status: 'paused',
    startedAt: startedAt,
    pausedAt: startedAt.add(const Duration(hours: 1, minutes: 2, seconds: 3)),
    sessionNotes: sessionNotes,
    exercises: [
      if (sets.isNotEmpty)
        WorkoutExercise(id: 'we1', workoutId: 'w1', exerciseId: 'e1', exerciseName: 'Back Squat', position: 0, sets: sets),
    ],
  );
}

WorkoutSet _set(
  String id,
  int position, {
  String weightMode = 'absolute',
  double? absoluteWeightKg = 100,
  double? percentage,
  int targetReps = 5,
  int? targetRepsMax,
  SetStatus status = SetStatus.pending,
  int? actualReps,
  double? actualWeightKg,
  double? actualRpe,
}) =>
    WorkoutSet(
      id: id,
      workoutExerciseId: 'we1',
      position: position,
      weightMode: weightMode,
      absoluteWeightKg: weightMode == 'absolute' ? absoluteWeightKg : null,
      percentage: percentage,
      targetReps: targetReps,
      targetRepsMax: targetRepsMax,
      status: status,
      loggedAt: status == SetStatus.pending ? null : DateTime(2026, 8, 11, 10, 30),
      actualReps: actualReps,
      actualWeightKg: actualWeightKg,
      actualRpe: actualRpe,
    );

// Starts on a stand-in "previous screen" (mirroring how FinishWorkoutScreen
// is always reached — pushed on top of WorkoutDetailScreen), so tests can
// push('/w1/finish') and exercise Save's context.pop() realistically.
GoRouter _router(Widget destination) => GoRouter(
  initialLocation: '/workouts/w1',
  routes: [
    GoRoute(
      path: '/workouts/w1',
      builder: (_, _) => const Text('destination:detail'),
    ),
    GoRoute(path: '/w1/finish', builder: (_, _) => destination),
    GoRoute(
      path: '/shell/training/workouts',
      builder: (_, _) => const Text('destination:list'),
    ),
  ],
);

void main() {
  testWidgets('shows the frozen duration computed from pausedAt', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ..._baseOverrides,
          workoutDetailProvider(
            'w1',
          ).overrideWith(() => _StubWorkoutDetailNotifier(_pausedWorkout())),
        ],
        child: const MaterialApp(home: FinishWorkoutScreen(workoutId: 'w1')),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('01:02:03'), findsOneWidget);
  });

  testWidgets(
    'Save calls finishWorkout with the typed notes and pops back to the previous screen',
    (tester) async {
      String? captured;
      var called = false;
      final router = _router(const FinishWorkoutScreen(workoutId: 'w1'));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ..._baseOverrides,
            workoutDetailProvider('w1').overrideWith(
              () => _StubWorkoutDetailNotifier(
                _pausedWorkout(),
                onFinish: (notes) {
                  called = true;
                  captured = notes;
                },
              ),
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      router.push('/w1/finish');
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Felt strong today');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(called, isTrue);
      expect(captured, 'Felt strong today');
      // Popped, not go()'d — a real back button/navigation exists on the
      // revealed screen, unlike go() which would have discarded it.
      expect(find.text('destination:detail'), findsOneWidget);
    },
  );

  testWidgets(
    'Discard opens a confirmation dialog; cancel leaves the session untouched',
    (tester) async {
      var called = false;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ..._baseOverrides,
            workoutDetailProvider('w1').overrideWith(
              () => _StubWorkoutDetailNotifier(
                _pausedWorkout(),
                onDiscard: () => called = true,
              ),
            ),
          ],
          child: const MaterialApp(home: FinishWorkoutScreen(workoutId: 'w1')),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();

      expect(find.text('Discard workout?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(called, isFalse);
      expect(find.byType(FinishWorkoutScreen), findsOneWidget);
    },
  );

  testWidgets(
    'confirming Discard calls discardSession and navigates to the workouts list',
    (tester) async {
      var called = false;
      final router = _router(const FinishWorkoutScreen(workoutId: 'w1'));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ..._baseOverrides,
            workoutDetailProvider('w1').overrideWith(
              () => _StubWorkoutDetailNotifier(
                _pausedWorkout(),
                onDiscard: () => called = true,
              ),
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      router.push('/w1/finish');
      await tester.pumpAndSettle();

      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      // Two "Discard" buttons now exist (the page's and the dialog's, both
      // FilledButtons) — tap the one inside the confirmation dialog.
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Discard'),
        ),
      );
      await tester.pumpAndSettle();

      expect(called, isTrue);
      expect(find.text('destination:list'), findsOneWidget);
    },
  );

  group('summary', () {
    Future<void> pumpSummary(
      WidgetTester tester,
      List<WorkoutSet> sets, {
      void Function(Map<String, ResolvedLoad>)? onResolved,
    }) async {
      final notifier = _StubWorkoutDetailNotifier(_pausedWorkout(sets: sets), onResolved: onResolved);
      final router = _router(const FinishWorkoutScreen(workoutId: 'w1'));
      await tester.pumpWidget(ProviderScope(
        overrides: [..._baseOverrides, workoutDetailProvider('w1').overrideWith(() => notifier)],
        child: MaterialApp.router(routerConfig: router),
      ));
      await tester.pumpAndSettle();
      router.push('/w1/finish');
      await tester.pumpAndSettle();
    }

    String rowText(WidgetTester tester, String id) =>
        tester.getSemantics(find.byKey(ValueKey('finish_set_$id'))).label;

    testWidgets('shows each set as it will be saved, with done, skipped and total load', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpSummary(tester, [
        _set('a', 0),
        _set('b', 1, status: SetStatus.done, actualReps: 5, actualWeightKg: 90, actualRpe: 9),
        _set('c', 2, status: SetStatus.done, actualReps: 3, actualWeightKg: 100),
        _set('d', 3, status: SetStatus.skipped),
        _set('e', 4, weightMode: 'percentage', percentage: 70, targetReps: 3, targetRepsMax: 5),
        _set('f', 5, status: SetStatus.done, actualReps: 5, actualWeightKg: 100),
      ]);

      expect(rowText(tester, 'a'), 'Set 1: 5 × 100 kg, as prescribed');
      expect(rowText(tester, 'b'), 'Set 2: 5 × 90 kg, was 100 kg, RPE 9');
      expect(rowText(tester, 'c'), 'Set 3: 3 × 100 kg, target 5');
      expect(rowText(tester, 'd'), 'Set 4: Skipped');
      // The bottom of the rep range, at the bottom of the %1RM resolved now.
      expect(rowText(tester, 'e'), 'Set 5: 3 × 70 kg, as prescribed');
      expect(rowText(tester, 'f'), 'Set 6: 5 × 100 kg');

      // 500 + 450 + 300 + 210 + 500.
      expect(find.text('5/6'), findsNWidgets(2), reason: 'the facts strip and the exercise header');
      expect(find.text('1'), findsWidgets);
      expect(find.text('1,960'), findsOneWidget);
      expect(find.byKey(const Key('finish_needs_weight')), findsNothing);
      handle.dispose();
    });

    testWidgets('an open-load set nobody logged asks for its weight', (tester) async {
      await pumpSummary(tester, [_set('o', 0, weightMode: 'open', targetReps: 8)]);
      expect(find.byKey(const Key('finish_needs_weight')), findsOneWidget);
      expect(find.text('1 set needs a weight'), findsOneWidget);
      await tester.tap(find.byKey(const Key('finish_add_weight')));
      await tester.pumpAndSettle();
      expect(find.text('Log Set 1'), findsOneWidget, reason: 'opens the Log set sheet');
    });

    testWidgets('Save hands finish_workout the percentage loads resolved now, and their 1RM', (tester) async {
      Map<String, ResolvedLoad>? resolved;
      await pumpSummary(
        tester,
        [_set('a', 0), _set('e', 1, weightMode: 'percentage', percentage: 72.5)],
        onResolved: (r) => resolved = r,
      );
      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(resolved!.keys, ['e']);
      expect(resolved!['e']!.toJson('e'),
          {'set_id': 'e', 'weight_kg': 72.5, 'one_rep_max_kg': 100.0, 'one_rep_max_estimated': false});
    });
  });
}
