import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nomorex/core/utils/date_formatter.dart';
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
  _StubWorkoutDetailNotifier(this._workout, {this.onFinish, this.onDiscard, this.onResolved, this.onTimes});
  Workout _workout;
  final void Function(String? sessionNotes)? onFinish;
  final void Function(Map<String, ResolvedLoad> resolved)? onResolved;
  final VoidCallback? onDiscard;
  final void Function(DateTime? startedAt, DateTime? finishedAt)? onTimes;

  @override
  Future<Workout> build(String workoutId) async => _workout;

  @override
  Future<void> finishWorkout({
    String? sessionNotes,
    Map<String, ResolvedLoad> resolved = const {},
    DateTime? startedAt,
    DateTime? finishedAt,
  }) async {
    onResolved?.call(resolved);
    onTimes?.call(startedAt, finishedAt);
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
  testWidgets('shows the total, start and finish, from when it was paused', (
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

    expect(find.text('1 h 2 min'), findsOneWidget);
    expect(find.text(formatTime(DateTime(2026, 8, 11, 10))), findsOneWidget);
    expect(find.text(formatTime(DateTime(2026, 8, 11, 11, 2))), findsOneWidget);
    expect(find.byKey(const Key('finish_long')), findsNothing);
    expect(find.byKey(const Key('finish_short')), findsNothing);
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

  group('times', () {
    final start = DateTime(2026, 8, 11, 17, 2, 30);

    Workout workout({required DateTime finish, DateTime? logged, int paused = 0}) => Workout(
      id: 'w1',
      userId: 'u1',
      title: 'Workout 1',
      date: DateTime(2026, 8, 11),
      updatedAt: start,
      workoutGroupId: 'g1',
      status: 'paused',
      startedAt: start,
      pausedAt: finish,
      totalPausedSeconds: paused,
      exercises: [
        if (logged != null)
          WorkoutExercise(id: 'we1', workoutId: 'w1', exerciseId: 'e1', exerciseName: 'Back Squat', position: 0, sets: [
            WorkoutSet(
              id: 'a',
              workoutExerciseId: 'we1',
              position: 0,
              weightMode: 'absolute',
              absoluteWeightKg: 100,
              targetReps: 5,
              status: SetStatus.done,
              actualReps: 5,
              actualWeightKg: 100,
              loggedAt: logged,
            ),
          ]),
      ],
    );

    Future<List<(DateTime?, DateTime?)>> pump(WidgetTester tester, Workout w, {Size size = const Size(390, 1200)}) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final saved = <(DateTime?, DateTime?)>[];
      final router = _router(const FinishWorkoutScreen(workoutId: 'w1'));
      await tester.pumpWidget(ProviderScope(
        overrides: [
          ..._baseOverrides,
          workoutDetailProvider('w1')
              .overrideWith(() => _StubWorkoutDetailNotifier(w, onTimes: (s, f) => saved.add((s, f)))),
        ],
        child: MaterialApp.router(routerConfig: router),
      ));
      await tester.pumpAndSettle();
      router.push('/w1/finish');
      await tester.pumpAndSettle();
      return saved;
    }

    Future<void> tap(WidgetTester tester, String key) async {
      await tester.ensureVisible(find.byKey(Key(key)));
      await tester.tap(find.byKey(Key(key)));
      await tester.pumpAndSettle();
    }

    testWidgets('unchanged times are left to the server', (tester) async {
      final saved = await pump(tester, workout(finish: DateTime(2026, 8, 11, 18, 0, 10)));
      expect(find.text('58 min'), findsOneWidget);
      await tap(tester, 'finish_time_start');
      await tap(tester, 'session_time_save');
      await tap(tester, 'finish_save');
      expect(saved, [(null, null)]);
    });

    /// Turns a wheel by [rows]: positive goes to later rows.
    Future<void> turn(WidgetTester tester, String wheel, int rows) async {
      final finder = find.byKey(Key('session_time_$wheel'));
      for (var i = 0; i < rows.abs(); i++) {
        await tester.tapAt(tester.getCenter(finder) + Offset(0, 44.0 * rows.sign));
        await tester.pumpAndSettle();
      }
    }

    FilledButton save(WidgetTester tester) => tester.widget(find.byKey(const Key('session_time_save')));

    testWidgets('the start is set on wheels, and only it is saved', (tester) async {
      final saved = await pump(tester, workout(finish: DateTime(2026, 8, 11, 18, 0, 10)));
      await tap(tester, 'finish_time_start');
      await turn(tester, 'hour', -1);
      await turn(tester, 'minute', 3);
      expect(find.text('Save · 1 h 55 min total'), findsOneWidget);
      await tap(tester, 'session_time_save');
      expect(find.text('1 h 55 min'), findsOneWidget);
      await tap(tester, 'finish_save');
      expect(saved, [(DateTime(2026, 8, 11, 16, 5), null)]);
    });

    testWidgets('dragging the hour leaves the minute alone', (tester) async {
      final saved = await pump(tester, workout(finish: DateTime(2026, 8, 11, 18, 0, 10)));
      await tap(tester, 'finish_time_start');
      await tester.drag(find.byKey(const Key('session_time_hour')), const Offset(0, 88));
      await tester.pumpAndSettle();
      await tap(tester, 'session_time_save');
      await tap(tester, 'finish_save');
      expect(saved, [(DateTime(2026, 8, 11, 15, 2), null)]);
    });

    testWidgets('the wheels take a mouse wheel and arrow keys on a wide screen', (tester) async {
      final saved = await pump(tester, workout(finish: DateTime(2026, 8, 11, 18, 0, 10)), size: const Size(1200, 1000));
      await tap(tester, 'finish_time_finish');
      expect(find.byType(Dialog), findsOneWidget);
      final mouse = TestPointer(1, PointerDeviceKind.mouse);
      mouse.hover(tester.getCenter(find.byKey(const Key('session_time_minute'))));
      // Small trackpad scrolls add up to a row; one mouse notch is one row.
      for (final dy in [-20.0, -30.0, -100.0]) {
        await tester.sendEventToBinding(mouse.scroll(Offset(0, dy)));
        await tester.pumpAndSettle();
      }
      expect(find.text('Save · 1 h 56 min total'), findsOneWidget);
      Focus.of(tester.element(find.descendant(
        of: find.byKey(const Key('session_time_hour')),
        matching: find.byType(ListWheelScrollView),
      ))).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      // 6:00 → 6:58 (the minutes go round) → 5:58 PM.
      expect(find.text('Save · 56 min total'), findsOneWidget);
      await tap(tester, 'session_time_save');
      await tap(tester, 'finish_save');
      expect(saved, [(null, DateTime(2026, 8, 11, 17, 58))]);
    });

    testWidgets('a time past the limits says why and cannot be saved, but can be passed through', (tester) async {
      await pump(tester, workout(finish: DateTime(2026, 8, 11, 18)));
      await tap(tester, 'finish_time_finish');
      await turn(tester, 'hour', -2);
      expect(find.textContaining('It has to be after the start, 5:02'), findsOneWidget);
      expect(save(tester).onPressed, isNull);
      await turn(tester, 'hour', 3);
      expect(find.text('Save · 1 h 58 min total'), findsOneWidget);
      expect(save(tester).onPressed, isNotNull);
    });

    testWidgets("a start can't be after the finish", (tester) async {
      await pump(tester, workout(finish: DateTime(2026, 8, 11, 18)));
      await tap(tester, 'finish_time_start');
      await turn(tester, 'hour', 2);
      expect(find.textContaining('It has to be before the finish, 6:00'), findsOneWidget);
      await turn(tester, 'period', -1);
      expect(find.text('Save · 10 h 58 min total'), findsOneWidget);
    });

    testWidgets("the finish can't be later than now", (tester) async {
      final now = DateTime.now();
      await pump(tester, Workout(
        id: 'w1', userId: 'u1', title: 'W', date: now, updatedAt: now, workoutGroupId: 'g1', status: 'paused',
        startedAt: now.subtract(const Duration(days: 2)), pausedAt: now,
      ));
      await tap(tester, 'finish_time_finish');
      // An hour on is later than now, except from 11 and 12 which wrap back.
      if (now.hour % 12 < 11) {
        await turn(tester, 'hour', 1);
        expect(find.text("It can't be later than now"), findsOneWidget);
        expect(save(tester).onPressed, isNull);
      }
    });

    testWidgets('each wheel is one adjustable control for a screen reader', (tester) async {
      final handle = tester.ensureSemantics();
      await pump(tester, workout(finish: DateTime(2026, 8, 11, 18)));
      await tap(tester, 'finish_time_start');
      expect(
        tester.getSemantics(find.byKey(const Key('session_time_hour'))),
        isSemantics(label: 'Hour', value: '5', isSlider: true, hasIncreaseAction: true, hasDecreaseAction: true),
      );
      expect(
        tester.getSemantics(find.byKey(const Key('session_time_period'))),
        isSemantics(label: 'AM or PM', value: 'PM', hasIncreaseAction: false, hasDecreaseAction: true),
      );
      handle.dispose();
    });

    testWidgets('the wheels fit a narrow phone with large text', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pump(tester, workout(finish: DateTime(2026, 8, 11, 18)), size: const Size(320, 1400));
      await tap(tester, 'finish_time_start');
      expect(find.byKey(const Key('session_time_wheels')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a workout left open overnight is fixed by the last logged set', (tester) async {
      final last = DateTime(2026, 8, 11, 18, 4, 20);
      final saved = await pump(tester, workout(finish: DateTime(2026, 8, 12, 7, 14), logged: last));
      expect(find.text('Did this really take 14 h 12 min?'), findsOneWidget);
      expect(find.text('Aug 11'), findsOneWidget);
      expect(find.text('Aug 12'), findsOneWidget);
      await tap(tester, 'finish_use_last_logged');
      expect(find.byKey(const Key('finish_long')), findsNothing);
      expect(find.text('1 h 2 min'), findsOneWidget);
      expect(find.text('Aug 12'), findsNothing);
      await tap(tester, 'finish_save');
      expect(saved, [(null, last)]);
    });

    testWidgets('with nothing logged, the long reminder has no shortcut and does not block Save', (tester) async {
      final saved = await pump(tester, workout(finish: DateTime(2026, 8, 12, 7, 14)));
      expect(find.byKey(const Key('finish_long')), findsOneWidget);
      expect(find.byKey(const Key('finish_use_last_logged')), findsNothing);
      await tap(tester, 'finish_save');
      expect(saved, [(null, null)]);
    });

    testWidgets('a very short workout asks for its real times', (tester) async {
      await pump(tester, workout(finish: DateTime(2026, 8, 11, 17, 3, 40)));
      expect(find.text('Only 1 min?'), findsOneWidget);
    });

    testWidgets('paused time comes off the total and is shown', (tester) async {
      await pump(tester, workout(finish: DateTime(2026, 8, 11, 18), paused: 600));
      expect(find.text('48 min'), findsOneWidget);
      expect(find.text('after 10 min paused'), findsOneWidget);
    });
  });
}
