import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nomorex/features/exercises/models/exercise.dart';
import 'package:nomorex/features/exercises/providers/exercises_provider.dart';
import 'package:nomorex/features/personal_bests/models/personal_best.dart';
import 'package:nomorex/features/personal_bests/providers/personal_bests_provider.dart';
import 'package:nomorex/features/personal_bests/screens/prs_view.dart';
import 'package:nomorex/features/personal_bests/widgets/finish_max_suggestions.dart';
import 'package:nomorex/features/profile/providers/profile_provider.dart';
import 'package:nomorex/features/programs/models/program.dart';
import 'package:nomorex/features/programs/models/program_day.dart';
import 'package:nomorex/features/programs/models/program_exercise.dart';
import 'package:nomorex/features/programs/models/program_set.dart';
import 'package:nomorex/features/programs/models/program_week.dart';
import 'package:nomorex/features/programs/widgets/max_check_in_sheet.dart';
import 'package:nomorex/features/workouts/models/workout.dart';
import 'package:nomorex/features/workouts/models/workout_exercise.dart';
import 'package:nomorex/features/workouts/models/workout_set.dart';
import 'package:nomorex/features/workouts/providers/finished_workouts_provider.dart';
import 'package:nomorex/features/workouts/providers/one_rep_max_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/program_fixtures.dart';

/// Records what it's asked to save instead of reaching Supabase.
class _SavingNotifier extends PersonalBestsNotifier {
  _SavingNotifier(this._items);
  final List<PersonalBest> _items;
  final accepted = <({String exerciseId, double weightKg, String source})>[];
  final added = <({double weightKg, MaxKind kind})>[];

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

  @override
  Future<String?> addPr({
    required String exerciseId,
    required double weightKg,
    required int reps,
    required DateTime date,
    String? notes,
    MaxKind kind = MaxKind.record,
    bool setsCurrentMax = true,
    DateTime? currentMaxOn,
    String? sourceWorkoutSetId,
  }) async {
    added.add((weightKg: weightKg, kind: kind));
    return 'new';
  }
}

class _FinishedNotifier extends MaxEvidenceWorkoutsNotifier {
  _FinishedNotifier(this._items);
  final List<Workout> _items;
  @override
  Future<List<Workout>> build() async => _items;
}

class _StubExercisesNotifier extends ExercisesNotifier {
  @override
  Future<List<Exercise>> build() async => const [];
}

final _today = DateTime.now();

/// A current max of 140 kg on Back Squat, set a month ago.
final _max = PersonalBest(
  id: 'pb',
  userId: 'u1',
  exerciseId: 'squat',
  exerciseName: 'Back Squat',
  weightKg: 140,
  reps: 1,
  date: _today.subtract(const Duration(days: 30)),
  updatedAt: _today.subtract(const Duration(days: 30)),
  kind: MaxKind.current,
);

/// 3 × 3 at 100 kg; the first came up a rep short: about 103 kg.
Workout _squats({DateTime? finishedAt}) => Workout(
      id: 'w1',
      userId: 'u1',
      title: 'Squats',
      date: finishedAt ?? _today,
      updatedAt: finishedAt ?? _today,
      workoutGroupId: 'g',
      finishedAt: finishedAt,
      exercises: [
        WorkoutExercise(
          id: 'we',
          workoutId: 'w1',
          exerciseId: 'squat',
          exerciseName: 'Back Squat',
          position: 0,
          sets: [
            WorkoutSet(
              id: 'set-1',
              workoutExerciseId: 'we',
              position: 0,
              weightMode: 'absolute',
              targetReps: 3,
              status: SetStatus.done,
              loggedAt: finishedAt ?? _today,
              actualWeightKg: 100,
              actualReps: 2,
            ),
          ],
        ),
      ],
    );

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('Maxes view', () {
    Future<_SavingNotifier> pump(WidgetTester tester) async {
      final notifier = _SavingNotifier([_max]);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            personalBestsProvider.overrideWith(() => notifier),
            maxEvidenceWorkoutsProvider
                .overrideWith(() => _FinishedNotifier([_squats(finishedAt: _today.subtract(const Duration(days: 9)))])),
            unitPreferenceProvider.overrideWithValue('kg'),
          ],
          child: const MaterialApp(home: Scaffold(body: PrsView())),
        ),
      );
      await tester.pumpAndSettle();
      return notifier;
    }

    testWidgets('a lift whose sets came up short shows the suggestion with its evidence', (tester) async {
      await pump(tester);

      expect(find.byKey(const Key('max_suggestion')), findsOneWidget);
      expect(find.textContaining('about 103 kg', findRichText: true), findsOneWidget);
      expect(find.textContaining('2 of 3 at 100 kg\u00A0≈\u00A0103'), findsOneWidget);
      expect(find.text('Update your Back Squat current max?'), findsOneWidget);
      expect(find.textContaining('Your all-time PR stays 140 kg'), findsOneWidget);
      expect(find.text('Use 103'), findsOneWidget);
      expect(find.text('Keep 140'), findsOneWidget);
    });

    testWidgets('Use saves it as a max taken from the set', (tester) async {
      final notifier = await pump(tester);

      await _tap(tester, find.byKey(const Key('max_suggestion_use')));
      expect(notifier.accepted.single, (exerciseId: 'squat', weightKg: 103.0, source: 'set-1'));
    });

    testWidgets('Keep hides it until newer sets arrive, and Undo brings it back', (tester) async {
      final notifier = await pump(tester);

      await _tap(tester, find.byKey(const Key('max_suggestion_keep')));
      expect(find.byKey(const Key('max_suggestion')), findsNothing);
      expect(find.textContaining('Keeping 140 kg'), findsOneWidget);
      expect(notifier.accepted, isEmpty);

      await _tap(tester, find.text('Undo'));
      expect(find.byKey(const Key('max_suggestion')), findsOneWidget);
    });
  });

  group('Finish screen', () {
    Future<(_SavingNotifier, List<List<FinishMaxAnswer>>)> pump(WidgetTester tester, {DateTime? finishedAt}) async {
      final notifier = _SavingNotifier([_max]);
      final answers = <List<FinishMaxAnswer>>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            personalBestsProvider.overrideWith(() => notifier),
            unitPreferenceProvider.overrideWithValue('kg'),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(child: FinishMaxSuggestions(workout: _squats(), finishedAt: finishedAt ?? DateTime.now(), onAnswered: answers.add)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return (notifier, answers);
    }

    testWidgets("today's short sets suggest a lower max, saved only with the workout", (tester) async {
      final (notifier, answers) = await pump(tester);

      expect(find.text('Back Squat was heavy today'), findsOneWidget);
      expect(find.text('2 of 3 at 100 kg\u00A0≈\u00A0103'), findsOneWidget);

      await _tap(tester, find.byKey(const Key('max_suggestion_use')));
      expect(find.text('Current max becomes 103 kg when you save. Your all-time PR stays 140 kg.'), findsOneWidget);
      expect(notifier.accepted, isEmpty);

      await answers.last.single.save!(notifier, DateTime.now());
      expect(notifier.accepted.single, (exerciseId: 'squat', weightKg: 103.0, source: 'set-1'));
    });

    testWidgets("a workout finished for an earlier day isn't called today's", (tester) async {
      await pump(tester, finishedAt: DateTime.now().subtract(const Duration(days: 1)));
      expect(find.text('Back Squat was heavy'), findsOneWidget);
    });

    testWidgets('Keep saves nothing; Undo brings the card back', (tester) async {
      final (_, answers) = await pump(tester);

      await _tap(tester, find.byKey(const Key('max_suggestion_keep')));
      expect(find.textContaining('Keeping 140 kg'), findsOneWidget);
      expect(answers.last.single.save, isNull);
      expect(answers.last.single.exerciseId, 'squat');

      await _tap(tester, find.byKey(const Key('max_suggestion_undo')));
      expect(find.byKey(const Key('max_suggestion')), findsOneWidget);
      expect(answers.last, isEmpty);
    });

    testWidgets('sets that fit the max suggest nothing', (tester) async {
      final notifier = _SavingNotifier([_max.copyWithWeight(105)]);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            personalBestsProvider.overrideWith(() => notifier),
            unitPreferenceProvider.overrideWithValue('kg'),
          ],
          child: MaterialApp(home: Scaffold(body: FinishMaxSuggestions(workout: _squats(), finishedAt: DateTime.now()))),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('max_suggestion')), findsNothing);
    });
  });

  group('program-start check-in', () {
    final program = Program(
      id: 'p1',
      userId: 'u1',
      name: 'Squat Block',
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
      weeks: [
        ProgramWeek(
          id: 'w1',
          programId: 'p1',
          weekNumber: 1,
          position: 0,
          days: [
            ProgramDay(
              id: 'd1',
              programWeekId: 'w1',
              dayNumber: 1,
              title: 'Day 1',
              position: 0,
              sessions: soloSession('d1', [
                ProgramExercise(
                  id: 'pe',
                  programDayId: 'd1',
                  exerciseId: 'squat',
                  exerciseName: 'Back Squat',
                  position: 0,
                  sets: const [
                    ProgramSet(id: 's', programExerciseId: 'pe', position: 0, weightMode: 'percentage', percentage: 80),
                  ],
                ),
              ]),
            ),
          ],
        ),
      ],
    );

    testWidgets('an up-to-date max that the sets contradict is asked about; Use saves on Start', (tester) async {
      final notifier = _SavingNotifier([_max]);
      final results = <bool>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            personalBestsProvider.overrideWith(() => notifier),
            maxEvidenceWorkoutsProvider
                .overrideWith(() => _FinishedNotifier([_squats(finishedAt: _today.subtract(const Duration(days: 9)))])),
            oneRepMaxByNameProvider.overrideWith((ref) async => {}),
            unitPreferenceProvider.overrideWithValue('kg'),
            exercisesProvider.overrideWith(() => _StubExercisesNotifier()),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => TextButton(
                  onPressed: () async =>
                      results.add(await runMaxCheckIn(context, ref, program: program, startDate: DateTime(2026, 12, 8))),
                  child: const Text('go'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();

      expect(find.text('Check your maxes'), findsOneWidget);
      expect(find.text("This program's back squat loads will be figured from it."), findsOneWidget);

      await _tap(tester, find.byKey(const Key('max_suggestion_use')));
      expect(find.text('Use 103 kg'), findsOneWidget);

      await _tap(tester, find.byKey(const Key('max_check_start')));
      expect(results, [true]);
      expect(notifier.accepted.single, (exerciseId: 'squat', weightKg: 103.0, source: 'set-1'));
      expect(notifier.added, isEmpty);
    });
  });
}

extension on PersonalBest {
  PersonalBest copyWithWeight(double kg) => PersonalBest(
        id: id,
        userId: userId,
        exerciseId: exerciseId,
        exerciseName: exerciseName,
        weightKg: kg,
        reps: reps,
        date: date,
        updatedAt: updatedAt,
        kind: kind,
      );
}
