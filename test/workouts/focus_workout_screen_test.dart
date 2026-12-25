import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nomorex/core/theme/app_theme.dart';
import 'package:nomorex/features/exercises/models/exercise.dart';
import 'package:nomorex/features/exercises/providers/exercises_provider.dart';
import 'package:nomorex/features/profile/providers/profile_provider.dart';
import 'package:nomorex/features/workouts/models/workout.dart';
import 'package:nomorex/features/workouts/models/workout_exercise.dart';
import 'package:nomorex/features/workouts/models/workout_set.dart';
import 'package:nomorex/features/workouts/providers/one_rep_max_provider.dart';
import 'package:nomorex/features/workouts/providers/workout_detail_provider.dart';
import 'package:nomorex/features/workouts/screens/focus_workout_screen.dart';
import 'package:nomorex/shared/models/one_rep_max.dart';
import 'package:nomorex/shared/models/set_measure.dart';

typedef _Row = ({SetStatus status, int? reps, double? rpe, double? kg, double? seconds});

/// Keeps what's logged, so the screen sees each save as it would from the
/// server.
class _LiveDetail extends WorkoutDetailNotifier {
  _LiveDetail(this._workout);
  Workout _workout;
  final _rows = <String, _Row>{};
  var _saves = 0;
  var _fail = false;

  @override
  Future<Workout> build(String workoutId) async => _current();

  Workout _current({String? status}) {
    final s = status ?? _workout.status;
    return _workout = Workout(
      id: _workout.id,
      userId: _workout.userId,
      title: _workout.title,
      date: _workout.date,
      updatedAt: _workout.updatedAt,
      workoutGroupId: _workout.workoutGroupId,
      status: s,
      startedAt: _workout.startedAt,
      pausedAt: s == 'paused' ? DateTime(2026, 12, 24, 9, 30) : null,
      exercises: [
        for (final ex in _workout.exercises)
          WorkoutExercise(
            id: ex.id,
            workoutId: ex.workoutId,
            exerciseId: ex.exerciseId,
            exerciseName: ex.exerciseName,
            position: ex.position,
            notes: ex.notes,
            sets: [for (final set in ex.sets) _apply(set)],
          ),
      ],
    );
  }

  WorkoutSet _apply(WorkoutSet s) {
    final row = _rows[s.id];
    if (row == null) return s;
    return WorkoutSet(
      id: s.id,
      workoutExerciseId: s.workoutExerciseId,
      position: s.position,
      weightMode: s.weightMode,
      measure: s.measure,
      targetAmount: s.targetAmount,
      scoreMeasure: s.scoreMeasure,
      targetReps: s.targetReps,
      targetRepsMax: s.targetRepsMax,
      percentage: s.percentage,
      absoluteWeightKg: s.absoluteWeightKg,
      status: row.status,
      loggedAt: row.status == SetStatus.pending ? null : DateTime(2026, 12, 24, 9, _rows.length),
      actualReps: row.reps,
      actualRpe: row.rpe,
      actualWeightKg: row.kg,
      actualDurationS: row.seconds,
    );
  }

  Future<void> _save(String id, _Row row) async {
    _saves++;
    await Future<void>.delayed(const Duration(milliseconds: 20));
    if (_fail) throw Exception('offline');
    _rows[id] = row;
    state = AsyncData(_current());
  }

  @override
  Future<void> logSet(
    String setId, {
    required int? reps,
    required double? rpe,
    required double? weightKg,
    double? durationS,
    double? distanceM,
    double? calories,
  }) =>
      _save(setId, (status: SetStatus.done, reps: reps, rpe: rpe, kg: weightKg, seconds: durationS));

  @override
  Future<void> skipSet(String setId) =>
      _save(setId, (status: SetStatus.skipped, reps: null, rpe: null, kg: null, seconds: null));

  @override
  Future<void> clearSetLog(String setId) =>
      _save(setId, (status: SetStatus.pending, reps: null, rpe: null, kg: null, seconds: null));

  @override
  Future<void> pauseWorkout() async => state = AsyncData(_current(status: 'paused'));

  @override
  Future<void> resumeWorkout() async => state = AsyncData(_current(status: 'in_progress'));
}

class _NoExercises extends ExercisesNotifier {
  @override
  Future<List<Exercise>> build() async => const [Exercise(id: 'ohs', name: 'Overhead Squat', isPredefined: true)];
}

WorkoutSet _set(
  String id, {
  String mode = 'percentage',
  double? pct,
  double? kg,
  int? reps = 3,
  int? repsMax,
  SetMeasure measure = SetMeasure.reps,
  double? amount,
  SetMeasure? score,
}) =>
    WorkoutSet(
      id: id,
      workoutExerciseId: 'we',
      position: 0,
      weightMode: mode,
      percentage: pct,
      absoluteWeightKg: kg,
      targetReps: reps,
      targetRepsMax: repsMax,
      measure: measure,
      targetAmount: amount,
      scoreMeasure: score,
    );

WorkoutExercise _ex(String id, String name, List<WorkoutSet> sets, {String? notes}) =>
    WorkoutExercise(id: 'we_$id', workoutId: 'w1', exerciseId: id, exerciseName: name, position: 0, notes: notes, sets: sets);

final _snatch = _ex('sn', 'Snatch', [_set('s1', pct: 70), _set('s2', pct: 75)], notes: 'No hook, no foot');
final _squat = _ex('bs', 'Back Squat', [_set('b1', mode: 'absolute', kg: 100, reps: 5, repsMax: 8)]);

Workout _workout(List<WorkoutExercise> exercises, {String status = 'in_progress'}) => Workout(
      id: 'w1',
      userId: 'u1',
      title: 'Day 1',
      date: DateTime(2026, 12, 24),
      updatedAt: DateTime(2026, 12, 24),
      workoutGroupId: 'g1',
      status: status,
      startedAt: DateTime(2026, 12, 24, 9),
      pausedAt: status == 'paused' ? DateTime(2026, 12, 24, 9, 30) : null,
      exercises: exercises,
    );

/// Bounded pumps: the running clock keeps pumpAndSettle from settling.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

const _phone = Size(390, 844);

Future<_LiveDetail> _pump(
  WidgetTester tester,
  Workout workout, {
  String unit = 'both',
  Map<String, OneRepMax> maxes = const {'sn': OneRepMax.measured(70)},
  Size size = _phone,
  double textScale = 1,
  bool deepLink = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final detail = _LiveDetail(workout);
  // The real shape: focus mode outside the shell, everything else inside it.
  final router = GoRouter(
    initialLocation: deepLink ? '/workouts/w1/focus' : '/workouts/w1',
    routes: [
      GoRoute(path: '/workouts/:id/focus', builder: (_, s) => FocusWorkoutScreen(workoutId: s.pathParameters['id']!)),
      ShellRoute(
        builder: (_, _, child) => Column(children: [const Text('SHELL', textDirection: TextDirection.ltr), Expanded(child: child)]),
        routes: [
          GoRoute(path: '/workouts/:id/finish', builder: (_, _) => const Scaffold(body: Text('finish'))),
          GoRoute(path: '/prs/add', builder: (_, _) => const Scaffold(body: Text('add pr'))),
          GoRoute(path: '/workouts/:id', builder: (_, _) => const Scaffold(body: Text('detail'))),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      workoutDetailProvider('w1').overrideWith(() => detail),
      oneRepMaxProvider.overrideWith((ref) async => maxes),
      oneRepMaxByNameProvider.overrideWith((ref) async => const {}),
      exercisesProvider.overrideWith(_NoExercises.new),
      unitPreferenceProvider.overrideWithValue(unit),
    ],
    child: MaterialApp.router(
      theme: AppTheme.dark(),
      routerConfig: router,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
    ),
  ));
  await _settle(tester);
  if (!deepLink) {
    router.push('/workouts/w1/focus');
    await _settle(tester);
  }
  return detail;
}

String _text(WidgetTester tester, String key) {
  final t = tester.widget<Text>(find.byKey(Key(key)));
  return t.data ?? t.textSpan!.toPlainText();
}

String _primary(WidgetTester tester) => tester
    .widget<Text>(find.descendant(of: find.byKey(const Key('focus_primary')), matching: find.byType(Text)))
    .data!;

Finder _inNext(String text) =>
    find.descendant(of: find.byKey(const Key('focus_next')), matching: find.textContaining(text, findRichText: true));

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(Key(key)));
  await _settle(tester);
}

/// Opens the log sheet from the main button and saves it as it is.
Future<void> _log(WidgetTester tester) async {
  await _tap(tester, 'focus_primary');
  await _tap(tester, 'log_set_save');
}

String _sheetSave(WidgetTester tester) => tester
    .widget<Text>(find.descendant(of: find.byKey(const Key('log_set_save')), matching: find.byType(Text)))
    .data!;

void main() {
  testWidgets('shows the first set: exercise, 1RM, load, progress and what comes next', (tester) async {
    await _pump(tester, _workout([_snatch, _squat]));

    expect(find.text('Snatch'), findsOneWidget);
    expect(find.text('No hook, no foot'), findsOneWidget);
    expect(find.text('Your 1RM'), findsOneWidget);
    expect(find.text('154 lbs / 70 kg'), findsOneWidget);
    expect(_text(tester, 'focus_set_heading'), 'Set 1 of 2');
    expect(find.text('Last set'), findsNothing);
    expect(_text(tester, 'focus_set_main'), '3 × 108 lbs');
    expect(find.text('49 kg'), findsOneWidget);
    expect(_text(tester, 'focus_set_detail'), '70% of 1RM');
    expect(find.text('Exercise 1 of 2'), findsOneWidget);
    expect(_text(tester, 'focus_sets_done'), '0 of 3 sets');
    expect(_inNext('Next: set 2 of 2'), findsOneWidget);
    expect(_inNext('3 × 116 lbs / 52.5 kg'), findsOneWidget);
    expect(_text(tester, 'focus_next_change'), '+8 lbs');
    expect(_primary(tester), 'Log set');
    expect(find.byIcon(Icons.edit_outlined), findsNothing);
    expect(find.text('How many more could you have done?'), findsNothing);
  });

  testWidgets('a whole workout runs to the Finish screen, which replaces focus mode', (tester) async {
    final detail = await _pump(tester, _workout([_snatch, _squat]));

    await _tap(tester, 'focus_primary');
    expect(detail._saves, 0, reason: 'the button only opens the sheet');
    expect(_sheetSave(tester), 'Log and next');
    await _tap(tester, 'log_set_save');
    expect(detail._rows['s1'], (status: SetStatus.done, reps: 3, rpe: null, kg: 49.0, seconds: null));
    expect(_text(tester, 'focus_set_heading'), 'Set 2 of 2');
    expect(find.text('Last set'), findsOneWidget);
    expect(_text(tester, 'focus_sets_done'), '1 of 3 sets');
    expect(_inNext('Next exercise'), findsOneWidget);
    expect(_inNext('Back Squat'), findsOneWidget);
    expect(_text(tester, 'focus_next_change'), '1 set');

    await _tap(tester, 'focus_skip');
    expect(detail._rows['s2']!.status, SetStatus.skipped);
    expect(find.text('Back Squat'), findsOneWidget);
    expect(find.text('Your 1RM'), findsNothing);
    expect(_text(tester, 'focus_set_main'), '5–8 × 220 lbs');
    expect(_inNext('Finish the workout'), findsOneWidget);
    expect(_primary(tester), 'Log set');

    await _tap(tester, 'focus_primary');
    expect(_sheetSave(tester), 'Log and finish');
    await _tap(tester, 'log_set_save');
    expect(detail._rows['b1']!.reps, 5, reason: 'the bottom of the range');
    expect(detail._workout.status, 'paused');
    expect(find.text('finish'), findsOneWidget);
    expect(find.text('SHELL'), findsOneWidget);

    GoRouter.of(tester.element(find.text('finish'))).pop();
    await _settle(tester);
    expect(find.text('detail'), findsOneWidget, reason: 'the Finish screen pops to the workout');
  });

  testWidgets('a failed save stays on the set and can be tried again', (tester) async {
    final detail = await _pump(tester, _workout([_snatch]));
    detail._fail = true;
    await _log(tester);
    expect(find.text("Couldn't save the log. Try again."), findsOneWidget);
    expect(_text(tester, 'focus_set_heading'), 'Set 1 of 2');

    detail
      .._fail = false
      .._saves = 0;
    await _log(tester);
    expect(detail._saves, 1);
    expect(find.byKey(const Key('focus_failure')), findsNothing);
    expect(_text(tester, 'focus_set_heading'), 'Set 2 of 2');
  });

  testWidgets('closing the log sheet stays; what was changed in it is logged', (tester) async {
    final detail = await _pump(tester, _workout([_snatch]), unit: 'kg');
    await _tap(tester, 'focus_primary');
    expect(find.text('How many more could you have done?'), findsOneWidget);

    await tester.tap(find.byTooltip('Close'));
    await _settle(tester);
    expect(detail._saves, 0);
    expect(_text(tester, 'focus_set_heading'), 'Set 1 of 2', reason: 'closing stays');

    await _tap(tester, 'focus_primary');
    await tester.tap(find.descendant(of: find.byKey(const Key('log_set_reps')), matching: find.byIcon(Icons.remove)));
    await tester.pump();
    await _tap(tester, 'log_set_save');
    expect(detail._rows['s1']!.reps, 2);
    expect(_text(tester, 'focus_set_heading'), 'Set 2 of 2');
  });

  testWidgets('looking back at a logged set shows its log; editing it stays there', (tester) async {
    final detail = await _pump(tester, _workout([_snatch]), unit: 'kg');
    detail._rows['s1'] = (status: SetStatus.done, reps: 2, rpe: 10, kg: 49, seconds: null);
    detail.state = AsyncData(detail._current());
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('focus_number_s2')));
    await _settle(tester);
    expect(_text(tester, 'focus_set_heading'), 'Set 2 of 2');
    await tester.tap(find.byKey(const ValueKey('focus_number_s1')));
    await _settle(tester);

    expect(_text(tester, 'focus_set_main'), '2 × 49 kg');
    expect(_text(tester, 'focus_set_detail'), 'Logged · 2 of 3 reps · RPE 10');
    expect(_primary(tester), 'Back to set 2');

    await _tap(tester, 'focus_edit');
    expect(_sheetSave(tester), 'Save');
    await tester.tap(find.descendant(of: find.byKey(const Key('log_set_reps')), matching: find.byIcon(Icons.add)));
    await tester.pump();
    await _tap(tester, 'log_set_save');
    expect(detail._rows['s1']!.reps, 3);
    expect(_text(tester, 'focus_set_heading'), 'Set 1 of 2');

    await _tap(tester, 'focus_primary');
    expect(_text(tester, 'focus_set_heading'), 'Set 2 of 2');
  });

  testWidgets('with no 1RM the lifter chooses a weight once, then it carries over', (tester) async {
    final detail = await _pump(
      tester,
      _workout([_ex('ohs', 'Overhead Squat', [_set('o1', pct: 75), _set('o2', pct: 75)])]),
      unit: 'kg',
    );
    expect(_text(tester, 'focus_set_main'), '3 × 75%');
    expect(_text(tester, 'focus_set_detail'), 'No 1RM yet');

    await _tap(tester, 'focus_primary');
    await _tap(tester, 'log_set_add_weight');
    await tester.enterText(
      find.descendant(of: find.byKey(const Key('log_set_weight')), matching: find.byType(TextField)),
      '40',
    );
    await tester.pump();
    await _tap(tester, 'log_set_save');
    expect(detail._rows['o1']!.kg, 40);

    expect(_text(tester, 'focus_set_main'), '3 × 40 kg');
    expect(_text(tester, 'focus_set_detail'), 'No 1RM yet · 75% of 1RM · Same as your last set');
    await _log(tester);
    expect(detail._rows['o2']!.kg, 40);
  });

  testWidgets('Set PR opens over focus mode and comes back to the same set', (tester) async {
    await _pump(tester, _workout([_ex('ohs', 'Overhead Squat', [_set('o1', pct: 75)])]));
    await tester.tap(find.text('Set PR'));
    await _settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('add pr'), findsOneWidget);
    GoRouter.of(tester.element(find.text('add pr'))).pop();
    await _settle(tester);
    expect(find.text('Overhead Squat'), findsOneWidget);
  });

  testWidgets('an open-load set says choose load; a timed set logs its time; a scored one offers its time', (tester) async {
    final detail = await _pump(
      tester,
      _workout([
        _ex('pl', 'Plank', [_set('p1', mode: 'none', reps: null, measure: SetMeasure.time, amount: 45)]),
        _ex('sp', 'Press', [_set('o1', mode: 'open')]),
        _ex('rw', 'Row', [
          _set('r1', mode: 'none', reps: null, measure: SetMeasure.distance, amount: 500, score: SetMeasure.time),
        ]),
      ]),
    );
    await _log(tester);
    expect(detail._rows['p1'], (status: SetStatus.done, reps: null, rpe: null, kg: null, seconds: 45.0));

    expect(_text(tester, 'focus_set_main'), '3 × choose load');
    await _tap(tester, 'focus_skip');

    expect(_text(tester, 'focus_set_detail'), 'for time');
    await _tap(tester, 'focus_primary');
    expect(find.byKey(const Key('log_set_time')), findsOneWidget);
  });

  testWidgets('pausing dims the clock and says so; sets can still be logged', (tester) async {
    final detail = await _pump(tester, _workout([_snatch]));
    await _tap(tester, 'focus_pause_toggle');
    expect(find.text('Paused'), findsOneWidget);
    expect(find.byTooltip('Resume workout'), findsOneWidget);
    await _log(tester);
    expect(detail._rows['s1']!.status, SetStatus.done);
    await _tap(tester, 'focus_pause_toggle');
    expect(find.text('Paused'), findsNothing);
  });

  testWidgets('leaving goes back to the workout, also from a link', (tester) async {
    await _pump(tester, _workout([_snatch]));
    await _tap(tester, 'focus_exit');
    expect(find.text('detail'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await _pump(tester, _workout([_snatch]), deepLink: true);
    expect(find.text('Snatch'), findsOneWidget);
    await _tap(tester, 'focus_exit');
    expect(find.text('detail'), findsOneWidget);
  });

  testWidgets("a workout that isn't started goes to its own screen", (tester) async {
    await _pump(tester, _workout([_snatch], status: 'finished'), deepLink: true);
    expect(find.text('detail'), findsOneWidget);
  });

  testWidgets('screen readers get the progress, the set numbers and the buttons', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, _workout([_snatch, _squat]));
    expect(
      tester.getSemantics(find.bySemanticsLabel('Workout progress')),
      isSemantics(label: 'Workout progress', value: 'Exercise 1 of 2, 0 of 3 sets'),
    );
    expect(find.bySemanticsLabel('Set 1'), findsOneWidget);
    expect(find.bySemanticsLabel('Set 2'), findsOneWidget);
    expect(find.bySemanticsLabel('Log set'), findsOneWidget);
    handle.dispose();
  });

  group('layout', () {
    final long = _workout([
      _ex(
        'sn',
        'Tempo Snatch Grip Romanian Deadlift from Blocks',
        [
          for (var i = 0; i < 12; i++)
            WorkoutSet(
              id: 's$i',
              workoutExerciseId: 'we',
              position: i,
              weightMode: 'percentage',
              percentage: 67.5,
              percentageMax: 72.5,
              targetReps: 8,
              targetRepsMax: 12,
              basisExerciseId: 'cj',
              basisExerciseName: 'Clean & Jerk',
              rpeMin: 7,
              rpeMax: 8.5,
            ),
        ],
        notes: 'Pause for two seconds below the knee and again at the hip, then lower for five. ' * 3,
      ),
    ]);

    for (final (name, size, scale) in [
      ('a small phone', const Size(320, 568), 1.0),
      ('a small phone with large text', const Size(320, 568), 2.0),
      ('a phone on its side', const Size(844, 390), 1.0),
      ('a wide window', const Size(1280, 800), 1.0),
    ]) {
      testWidgets('nothing overflows and the buttons show on $name', (tester) async {
        await _pump(
          tester,
          long,
          size: size,
          textScale: scale,
          maxes: const {'cj': OneRepMax.estimated(312.5)},
        );
        expect(tester.takeException(), isNull);
        final button = tester.getRect(find.byKey(const Key('focus_primary')));
        expect(button.bottom, lessThanOrEqualTo(size.height));
        expect(button.width, lessThanOrEqualTo(560));
      });
    }
  });
}
