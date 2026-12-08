import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nomorex/core/utils/one_rep_max_formula.dart';
import 'package:nomorex/features/personal_bests/models/personal_best.dart';
import 'package:nomorex/features/personal_bests/providers/personal_bests_provider.dart';
import 'package:nomorex/features/personal_bests/utils/max_evidence.dart';
import 'package:nomorex/features/profile/providers/profile_provider.dart';
import 'package:nomorex/features/programs/utils/run_max_prompt.dart';
import 'package:nomorex/features/programs/widgets/run_max_change_notes.dart';
import 'package:nomorex/features/programs/widgets/run_max_prompt_sheet.dart';
import 'package:nomorex/features/workouts/models/workout.dart';
import 'package:nomorex/features/workouts/models/workout_exercise.dart';
import 'package:nomorex/features/workouts/models/workout_set.dart';
import 'package:nomorex/features/workouts/providers/finished_workouts_provider.dart';

const _formula = OneRepMaxFormula.brzycki;
final _now = DateTime(2026, 12, 7, 18);

/// A current max of 142.9 kg (315 lbs) on Back Squat, set in October.
final _max = PersonalBest(
  id: 'pb-old',
  userId: 'u1',
  exerciseId: 'squat',
  exerciseName: 'Back Squat',
  weightKg: 142.9,
  reps: 1,
  date: DateTime(2026, 10, 1),
  updatedAt: DateTime(2026, 10, 1),
  kind: MaxKind.current,
);

enum _Feel { hard, easy, fine }

/// One squat session of 3 × 3 at 80%, logged as [feel] says.
Workout _session(String id, DateTime finishedAt, _Feel feel, {String run = 'run1', bool finished = true}) {
  WorkoutSet set(int i, {required int reps, double? rpe}) => WorkoutSet(
        id: '$id-s$i',
        workoutExerciseId: '$id-we',
        position: i,
        weightMode: 'percentage',
        percentage: 80,
        targetReps: 3,
        rpeMin: 8,
        status: SetStatus.done,
        loggedAt: finishedAt,
        actualWeightKg: 114.3,
        actualReps: reps,
        actualRpe: rpe,
      );
  final sets = switch (feel) {
    _Feel.hard => [set(0, reps: 2, rpe: 10), set(1, reps: 3, rpe: 10), set(2, reps: 3, rpe: 10)],
    _Feel.easy => [set(0, reps: 3, rpe: 6), set(1, reps: 3, rpe: 6), set(2, reps: 3, rpe: 7)],
    _Feel.fine => [set(0, reps: 3, rpe: 8), set(1, reps: 3, rpe: 8), set(2, reps: 3, rpe: 8.5)],
  };
  return Workout(
    id: id,
    userId: 'u1',
    title: 'Week 1 · Day $id',
    date: finishedAt,
    updatedAt: finishedAt,
    workoutGroupId: 'g-$id',
    status: finished ? 'finished' : 'paused',
    finishedAt: finished ? finishedAt : null,
    programInstanceId: run,
    programName: 'ZT 6 Week Program',
    exercises: [
      WorkoutExercise(id: '$id-we', workoutId: id, exerciseId: 'squat', exerciseName: 'Back Squat', position: 0, sets: sets),
    ],
  );
}

List<RunMaxPrompt> _prompts(Workout session, List<Workout> finished, {Map<String, DateTime> keeps = const {}}) =>
    runMaxPrompts(session: session, finished: finished, entries: [_max], formula: _formula, now: _now, keeps: keeps);

void main() {
  group('runMaxPrompts', () {
    test('three hard squat sessions in a run lead to one prompt to lower it', () {
      final prompts = _prompts(_session('3', _now, _Feel.hard, finished: false), [
        _session('2', DateTime(2026, 12, 4), _Feel.hard),
        _session('1', DateTime(2026, 12, 1), _Feel.hard),
      ]);

      final prompt = prompts.single;
      expect(prompt.lower, isTrue);
      expect(prompt.exerciseId, 'squat');
      expect(prompt.agreeing, 3);
      expect(prompt.sessions.map((s) => s.workout.id), ['3', '2', '1']);
      expect(prompt.suggestion.kg, lessThan(142.9 * 0.95));
    });

    test('2 of the last 3 is enough; 1 is not', () {
      expect(
        _prompts(_session('3', _now, _Feel.hard), [
          _session('2', DateTime(2026, 12, 4), _Feel.fine),
          _session('1', DateTime(2026, 12, 1), _Feel.hard),
        ]),
        hasLength(1),
      );
      expect(
        _prompts(_session('3', _now, _Feel.hard), [
          _session('2', DateTime(2026, 12, 4), _Feel.fine),
          _session('1', DateTime(2026, 12, 1), _Feel.fine),
        ]),
        isEmpty,
      );
    });

    test('only the latest 3 sessions count', () {
      expect(
        _prompts(_session('4', _now, _Feel.hard), [
          _session('3', DateTime(2026, 12, 5), _Feel.fine),
          _session('2', DateTime(2026, 12, 3), _Feel.fine),
          _session('1', DateTime(2026, 12, 1), _Feel.hard),
        ]),
        isEmpty,
      );
    });

    test("other runs' sessions don't count", () {
      expect(
        _prompts(_session('3', _now, _Feel.hard), [
          _session('2', DateTime(2026, 12, 4), _Feel.hard, run: 'other'),
          _session('1', DateTime(2026, 12, 1), _Feel.fine),
        ]),
        isEmpty,
      );
    });

    test('effort well under target, twice, offers to raise it', () {
      final easyMax = PersonalBest(
        id: 'pb',
        userId: 'u1',
        exerciseId: 'squat',
        exerciseName: 'Back Squat',
        weightKg: 115,
        reps: 1,
        date: DateTime(2026, 10, 1),
        updatedAt: DateTime(2026, 10, 1),
      );
      final prompts = runMaxPrompts(
        session: _session('2', _now, _Feel.easy),
        finished: [_session('1', DateTime(2026, 12, 4), _Feel.easy)],
        entries: [easyMax],
        formula: _formula,
        now: _now,
      );
      expect(prompts.single.lower, isFalse);
      expect(prompts.single.suggestion.kg, greaterThan(115 * 1.05));
    });

    test('a kept max waits for sessions after the Keep', () {
      expect(
        _prompts(
          _session('3', _now, _Feel.fine),
          [_session('2', DateTime(2026, 12, 4), _Feel.hard), _session('1', DateTime(2026, 12, 1), _Feel.hard)],
          keeps: {'squat': DateTime(2026, 12, 5)},
        ),
        isEmpty,
      );
    });

    test('a workout outside a run asks nothing', () {
      final loose = _session('3', _now, _Feel.hard);
      final session = Workout(
        id: loose.id,
        userId: 'u1',
        title: 'Squats',
        date: _now,
        updatedAt: _now,
        workoutGroupId: 'g',
        exercises: loose.exercises,
      );
      expect(_prompts(session, [_session('2', DateTime(2026, 12, 4), _Feel.hard)]), isEmpty);
    });
  });

  group('runMaxChanges', () {
    final fromRun = PersonalBest(
      id: 'pb-new',
      userId: 'u1',
      exerciseId: 'squat',
      exerciseName: 'Back Squat',
      weightKg: 115.5,
      reps: 1,
      date: DateTime(2026, 12, 6),
      updatedAt: DateTime(2026, 12, 6),
      kind: MaxKind.fromWorkout,
      sourceWorkoutSetId: '2-s0',
    );

    test("a max taken from the run's sets is noted with the one it replaced", () {
      final changes = runMaxChanges(
        runId: 'run1',
        finished: [_session('2', DateTime(2026, 12, 6), _Feel.hard)],
        entries: [_max, fromRun],
        formula: _formula,
      );
      expect(changes.single.entry.id, 'pb-new');
      expect(changes.single.kg, 115.5);
      expect(changes.single.wasKg, 142.9);
      expect(changes.single.lowered, isTrue);
    });

    test("another run's change, or one replaced since, isn't noted", () {
      expect(
        runMaxChanges(
          runId: 'run2',
          finished: [_session('2', DateTime(2026, 12, 6), _Feel.hard)],
          entries: [_max, fromRun],
          formula: _formula,
        ),
        isEmpty,
      );
      final later = PersonalBest(
        id: 'pb-later',
        userId: 'u1',
        exerciseId: 'squat',
        exerciseName: 'Back Squat',
        weightKg: 120,
        reps: 1,
        date: DateTime(2026, 12, 7),
        updatedAt: DateTime(2026, 12, 7),
        kind: MaxKind.current,
      );
      expect(
        runMaxChanges(
          runId: 'run1',
          finished: [_session('2', DateTime(2026, 12, 6), _Feel.hard)],
          entries: [_max, fromRun, later],
          formula: _formula,
        ),
        isEmpty,
      );
    });

    testWidgets('the run screen note says what changed, and Undo deletes it', (tester) async {
      final notifier = _DeletingNotifier([_max, fromRun]);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            personalBestsProvider.overrideWith(() => notifier),
            finishedWorkoutsProvider.overrideWith(() => _Finished([_session('2', DateTime(2026, 12, 6), _Feel.hard)])),
            unitPreferenceProvider.overrideWithValue('kg'),
          ],
          child: const MaterialApp(home: Scaffold(body: RunMaxChangeNotes(instanceId: 'run1'))),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Back Squat max lowered to 115.5 kg'), findsOneWidget);
      expect(find.text('On Dec 6. Was 142.9 kg. Sessions from now on use it.'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(notifier.deleted, ['pb-new']);
    });
  });

  group('the prompt', () {
    late RunMaxPrompt prompt;
    setUp(() {
      prompt = _prompts(_session('3', _now, _Feel.hard, finished: false), [
        _session('2', DateTime(2026, 12, 4), _Feel.hard),
        _session('1', DateTime(2026, 12, 1), _Feel.hard),
      ]).single;
    });

    Future<List<RunMaxAnswer>> pump(WidgetTester tester) async {
      final answers = <RunMaxAnswer>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async => answers.add(await showRunMaxPrompt(
                  context,
                  prompt: prompt,
                  programName: 'ZT 6 Week Program',
                  unit: 'lbs',
                  bestKg: liftBestKg(prompt.maxes, _formula),
                )),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      return answers;
    }

    testWidgets('says what the sessions show and what changes', (tester) async {
      await pump(tester);

      expect(find.text('Back Squat has been hard 3 sessions running'), findsOneWidget);
      expect(find.textContaining('your current max of 315 lbs', findRichText: true), findsOneWidget);
      expect(find.text('2 of 3 at 252 lbs · RPE 10'), findsNWidgets(3));
      expect(
        find.text('Only the sessions still to come change. Finished sessions keep their loads, and your best stays 315 lbs.'),
        findsOneWidget,
      );
      expect(find.textContaining('Lower to'), findsOneWidget);
      expect(find.text('Keep 315'), findsOneWidget);
    });

    testWidgets('Lower to … answers with the rounded suggestion', (tester) async {
      final answers = await pump(tester);
      await tester.ensureVisible(find.byKey(const Key('run_max_prompt_use')));
      await tester.tap(find.byKey(const Key('run_max_prompt_use')));
      await tester.pumpAndSettle();

      final use = answers.single as RunMaxUse;
      expect(use.weightKg, closeTo(prompt.suggestion.kg, 0.5));
    });

    testWidgets('Keep, and closing it, both keep the max', (tester) async {
      final answers = await pump(tester);
      await tester.ensureVisible(find.byKey(const Key('run_max_prompt_keep')));
      await tester.tap(find.byKey(const Key('run_max_prompt_keep')));
      await tester.pumpAndSettle();
      expect(answers.single, isA<RunMaxKeep>());
    });

    testWidgets('dismissing it keeps the max', (tester) async {
      final answers = await pump(tester);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(answers.single, isA<RunMaxKeep>());
    });
  });
}

class _DeletingNotifier extends PersonalBestsNotifier {
  _DeletingNotifier(this._items);
  final List<PersonalBest> _items;
  final deleted = <String>[];

  @override
  Future<List<PersonalBest>> build() async => _items;

  @override
  Future<void> deletePr(String id) async => deleted.add(id);
}

class _Finished extends FinishedWorkoutsNotifier {
  _Finished(this._items);
  final List<Workout> _items;
  @override
  Future<List<Workout>> build() async => _items;
}
