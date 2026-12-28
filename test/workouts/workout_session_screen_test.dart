import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nomorex/features/profile/providers/profile_provider.dart';
import 'package:nomorex/features/workouts/models/workout.dart';
import 'package:nomorex/features/workouts/models/workout_exercise.dart';
import 'package:nomorex/features/workouts/models/workout_set.dart';
import 'package:nomorex/features/workouts/providers/workout_detail_provider.dart';
import 'package:nomorex/features/workouts/screens/workout_session_screen.dart';

class _StubDetail extends WorkoutDetailNotifier {
  _StubDetail(this._workout);
  final Workout _workout;
  @override
  Future<Workout> build(String workoutId) async => _workout;
}

Workout _session() {
  final finishedAt = DateTime(2026, 12, 2, 10, 22, 54);
  return Workout(
    id: 'w1',
    userId: 'u1',
    title: 'Day 3',
    date: DateTime(2026, 12, 2),
    updatedAt: finishedAt,
    workoutGroupId: 'g1',
    status: 'finished',
    startedAt: DateTime(2026, 12, 2, 10),
    finishedAt: finishedAt,
    sessionNotes: 'Snatches felt fast',
    exercises: [
      WorkoutExercise(id: 'we1', workoutId: 'w1', exerciseId: 'e1', exerciseName: 'Snatch', position: 0, sets: [
        // Assumed as prescribed at the finish: the stored 63 kg, whatever the
        // lifter's 1RM is today.
        const WorkoutSet(
          id: 'a',
          workoutExerciseId: 'we1',
          position: 0,
          weightMode: 'percentage',
          percentage: 70,
          targetReps: 3,
          status: SetStatus.done,
          actualReps: 3,
          actualWeightKg: 63,
        ),
        const WorkoutSet(
          id: 'b',
          workoutExerciseId: 'we1',
          position: 1,
          weightMode: 'percentage',
          percentage: 70,
          targetReps: 3,
          status: SetStatus.skipped,
        ),
        // Logged heavier and for more reps than prescribed: the stored
        // prescription (67.5 kg) is what it's compared with.
        WorkoutSet(
          id: 'd',
          workoutExerciseId: 'we1',
          position: 3,
          weightMode: 'percentage',
          percentage: 75,
          targetReps: 3,
          status: SetStatus.done,
          loggedAt: DateTime(2026, 12, 2, 10, 15),
          actualReps: 4,
          actualWeightKg: 79.4,
          resolvedWeightKg: 67.5,
        ),
        // An open-load set nobody logged: reps only, and no "needs a
        // weight" card on a finished session.
        const WorkoutSet(
          id: 'c',
          workoutExerciseId: 'we1',
          position: 2,
          weightMode: 'open',
          targetReps: 5,
          status: SetStatus.done,
          actualReps: 5,
        ),
      ]),
    ],
  );
}

void main() {
  testWidgets('shows a finished session read-only, with its stored loads and the total in both units',
      (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        workoutDetailProvider('w1').overrideWith(() => _StubDetail(_session())),
        unitPreferenceProvider.overrideWithValue('both'),
      ],
      child: const MaterialApp(home: WorkoutSessionScreen(workoutId: 'w1')),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Day 3'), findsWidgets);
    expect(find.text('Dec 2, 2026 · 10:00 – 10:22\u202FAM · 22 min'), findsOneWidget);
    expect(find.text('Snatches felt fast'), findsOneWidget);

    expect(find.text('3/4'), findsWidgets);
    expect(find.text('1,117'), findsOneWidget, reason: '3 × 63 + 4 × 79.4 = 506.6 kg ≈ 1,117 lbs');
    expect(find.text('lbs lifted'), findsOneWidget);
    expect(find.text('507 kg'), findsOneWidget);
    expect(tester.getSemantics(find.byKey(const ValueKey('finish_set_d'))).label,
        'Set 3: 4 × 175 lbs / 79.4 kg, was 149 lbs / 67.5 kg, target 3');

    expect(tester.getSemantics(find.byKey(const ValueKey('finish_set_a'))).label,
        'Set 1: 3 × 139 lbs / 63 kg, as prescribed');
    expect(tester.getSemantics(find.byKey(const ValueKey('finish_set_a'))).flagsCollection.isButton, isFalse);
    expect(find.textContaining("Sets you didn't log"), findsNothing);
    expect(find.byKey(const Key('finish_needs_weight')), findsNothing);
    handle.dispose();
  });
}
