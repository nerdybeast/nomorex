import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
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

class _Detail extends WorkoutDetailNotifier {
  _Detail(this._workout, this.onFinish);
  final Workout _workout;
  final VoidCallback onFinish;

  @override
  Future<Workout> build(String workoutId) async => _workout;

  @override
  Future<void> finishWorkout({
    String? sessionNotes,
    Map<String, ResolvedLoad> resolved = const {},
    DateTime? startedAt,
    DateTime? finishedAt,
  }) async {
    onFinish();
  }
}

class _Maxes extends PersonalBestsNotifier {
  _Maxes(this._items);
  final List<PersonalBest> _items;
  final accepted = <({String exerciseId, double weightKg, String source})>[];

  @override
  Future<List<PersonalBest>> build() async => _items;

  @override
  Future<String?> acceptSuggestedMax({
    required String exerciseId,
    required double weightKg,
    required String sourceWorkoutSetId,
    DateTime? date,
  }) async {
    accepted.add((exerciseId: exerciseId, weightKg: weightKg, source: sourceWorkoutSetId));
    return 'new';
  }
}

class _Finished extends MaxEvidenceWorkoutsNotifier {
  _Finished(this._items);
  final List<Workout> _items;
  @override
  Future<List<Workout>> build() async => _items;
}

final _today = DateTime.now();

final _max = PersonalBest(
  id: 'pb',
  userId: 'u1',
  exerciseId: 'squat',
  exerciseName: 'Back Squat',
  weightKg: 140,
  reps: 1,
  date: _today.subtract(const Duration(days: 40)),
  updatedAt: _today.subtract(const Duration(days: 40)),
  kind: MaxKind.current,
);

/// A squat session in run1 where every set of 3 at 80% went 2 of 3.
Workout _hard(String id, {DateTime? finishedAt, bool live = false}) {
  final at = finishedAt ?? _today;
  return Workout(
    id: id,
    userId: 'u1',
    title: 'Day $id',
    date: at,
    updatedAt: at,
    workoutGroupId: 'g-$id',
    status: live ? 'paused' : 'finished',
    startedAt: live ? at.subtract(const Duration(hours: 1)) : null,
    pausedAt: live ? at : null,
    finishedAt: live ? null : at,
    programInstanceId: 'run1',
    programName: 'Squat Block',
    exercises: [
      WorkoutExercise(
        id: '$id-we',
        workoutId: id,
        exerciseId: 'squat',
        exerciseName: 'Back Squat',
        position: 0,
        sets: [
          for (var i = 0; i < 3; i++)
            WorkoutSet(
              id: '$id-s$i',
              workoutExerciseId: '$id-we',
              position: i,
              weightMode: 'percentage',
              percentage: 80,
              targetReps: 3,
              status: SetStatus.done,
              loggedAt: at,
              actualWeightKg: 112,
              actualReps: 2,
            ),
        ],
      ),
    ],
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('saving a third hard session in a run asks once; Lower saves the new max', (tester) async {
    var finished = false;
    final detail = _Detail(_hard('w1', live: true), () => finished = true);
    final maxes = _Maxes([_max]);
    final router = GoRouter(
      initialLocation: '/workouts/w1',
      routes: [
        GoRoute(path: '/workouts/w1', builder: (_, _) => const Scaffold(body: Text('destination:detail'))),
        GoRoute(path: '/w1/finish', builder: (_, _) => const FinishWorkoutScreen(workoutId: 'w1')),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workoutDetailProvider('w1').overrideWith(() => detail),
          personalBestsProvider.overrideWith(() => maxes),
          repBestsProvider.overrideWith((ref, id) async => const []),
          maxEvidenceWorkoutsProvider.overrideWith(() => _Finished([
                _hard('w0', finishedAt: _today.subtract(const Duration(days: 3))),
                _hard('wm', finishedAt: _today.subtract(const Duration(days: 6))),
              ])),
          oneRepMaxProvider.overrideWith((ref) async => {'squat': const OneRepMax.measured(140)}),
          oneRepMaxByNameProvider.overrideWith((ref) async => const <String, OneRepMax>{}),
          unitPreferenceProvider.overrideWithValue('kg'),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    router.push('/w1/finish');
    await tester.pumpAndSettle();

    final save = find.byKey(const Key('finish_save'));
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();

    expect(finished, isTrue);
    expect(find.text('Back Squat has been hard 3 sessions running'), findsOneWidget);
    expect(find.textContaining('Squat Block works its back squat loads', findRichText: true), findsOneWidget);

    final lower = find.byKey(const Key('run_max_prompt_use'));
    await tester.ensureVisible(lower);
    await tester.pumpAndSettle();
    await tester.tap(lower);
    await tester.pumpAndSettle();

    expect(maxes.accepted.single.exerciseId, 'squat');
    expect(maxes.accepted.single.weightKg, lessThan(140 * 0.95));
    expect(find.text('Back Squat has been hard 3 sessions running'), findsNothing);
    expect(find.text('destination:detail'), findsOneWidget);
  });

  testWidgets('a lift already answered on the Finish screen is not asked again', (tester) async {
    var finished = false;
    final detail = _Detail(_hard('w1', live: true), () => finished = true);
    final maxes = _Maxes([_max]);
    final router = GoRouter(
      initialLocation: '/workouts/w1',
      routes: [
        GoRoute(path: '/workouts/w1', builder: (_, _) => const Scaffold(body: Text('destination:detail'))),
        GoRoute(path: '/w1/finish', builder: (_, _) => const FinishWorkoutScreen(workoutId: 'w1')),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workoutDetailProvider('w1').overrideWith(() => detail),
          personalBestsProvider.overrideWith(() => maxes),
          repBestsProvider.overrideWith((ref, id) async => const []),
          maxEvidenceWorkoutsProvider.overrideWith(() => _Finished([
                _hard('w0', finishedAt: _today.subtract(const Duration(days: 3))),
              ])),
          oneRepMaxProvider.overrideWith((ref) async => {'squat': const OneRepMax.measured(140)}),
          oneRepMaxByNameProvider.overrideWith((ref) async => const <String, OneRepMax>{}),
          unitPreferenceProvider.overrideWithValue('kg'),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    router.push('/w1/finish');
    await tester.pumpAndSettle();

    final keep = find.byKey(const Key('max_suggestion_keep'));
    await tester.ensureVisible(keep);
    await tester.pumpAndSettle();
    await tester.tap(keep);
    await tester.pumpAndSettle();

    final save = find.byKey(const Key('finish_save'));
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();

    expect(finished, isTrue);
    expect(find.byKey(const Key('run_max_prompt')), findsNothing);
    expect(maxes.accepted, isEmpty);
    expect(find.text('destination:detail'), findsOneWidget);
  });
}
