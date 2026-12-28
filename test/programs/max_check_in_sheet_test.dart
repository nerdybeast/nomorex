import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nomorex/features/exercises/models/exercise.dart';
import 'package:nomorex/features/exercises/providers/exercises_provider.dart';
import 'package:nomorex/features/personal_bests/models/personal_best.dart';
import 'package:nomorex/features/personal_bests/providers/personal_bests_provider.dart';
import 'package:nomorex/features/profile/providers/profile_provider.dart';
import 'package:nomorex/features/programs/models/program.dart';
import 'package:nomorex/features/programs/models/program_day.dart';
import 'package:nomorex/features/programs/models/program_exercise.dart';
import 'package:nomorex/features/programs/models/program_set.dart';
import 'package:nomorex/features/programs/models/program_week.dart';
import 'package:nomorex/features/programs/widgets/max_check_in_sheet.dart';
import 'package:nomorex/features/workouts/providers/one_rep_max_provider.dart';

import '../support/program_fixtures.dart';

/// Keeps what it's asked to save, so a test can read it back.
class _SavingPersonalBestsNotifier extends PersonalBestsNotifier {
  _SavingPersonalBestsNotifier(this._items);
  final List<PersonalBest> _items;
  final saved = <({String exerciseId, double weightKg, int reps, MaxKind kind})>[];

  @override
  Future<List<PersonalBest>> build() async => _items;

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
    saved.add((exerciseId: exerciseId, weightKg: weightKg, reps: reps, kind: kind));
    return 'new-${saved.length}';
  }
}

/// Finds or "creates" exercises by name without Supabase.
class _StubExercisesNotifier extends ExercisesNotifier {
  final ensured = <String>[];

  @override
  Future<List<Exercise>> build() async => const [];

  @override
  Future<Exercise> ensureExerciseByName(String name) async {
    ensured.add(name);
    return Exercise(id: 'mine-${name.toLowerCase()}', name: name, isPredefined: false);
  }
}

ProgramExercise _lift(String id, String exerciseId, String name, String mode) => ProgramExercise(
      id: id,
      programDayId: 'd1',
      exerciseId: exerciseId,
      exerciseName: name,
      position: 0,
      sets: [
        ProgramSet(
          id: '$id-s',
          programExerciseId: id,
          position: 0,
          weightMode: mode,
          percentage: mode == 'percentage' ? 80 : null,
          absoluteWeightKg: mode == 'absolute' ? 60 : null,
        ),
      ],
    );

Program _program(List<ProgramExercise> exercises) => Program(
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
              sessions: soloSession('d1', exercises),
            ),
          ],
        ),
      ],
    );

PersonalBest _pb(String exerciseId, String name, double kg, DateTime date) => PersonalBest(
      id: '$exerciseId-pb',
      userId: 'u1',
      exerciseId: exerciseId,
      exerciseName: name,
      weightKg: kg,
      reps: 1,
      date: date,
      updatedAt: date,
    );

final _squat = _lift('a', 'squat', 'Back Squat', 'percentage');
final _cj = _lift('b', 'cj', 'Clean and Jerk', 'percentage');
final _oldSquat = _pb('squat', 'Back Squat', 140, DateTime(2024, 3, 12));

/// Pumps a button that runs the check-in for [program] and records what it
/// returns in the list it gives back.
Future<List<bool>> _pump(
  WidgetTester tester, {
  required Program program,
  required _SavingPersonalBestsNotifier notifier,
  _StubExercisesNotifier? exercises,
  bool foreign = false,
}) async {
  final results = <bool>[];
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        personalBestsProvider.overrideWith(() => notifier),
        oneRepMaxByNameProvider.overrideWith((ref) async => {}),
        unitPreferenceProvider.overrideWithValue('kg'),
        exercisesProvider.overrideWith(() => exercises ?? _StubExercisesNotifier()),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () async => results.add(await runMaxCheckIn(
                context,
                ref,
                program: program,
                startDate: DateTime(2026, 12, 8),
                foreign: foreign,
              )),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('go'));
  await tester.pumpAndSettle();
  return results;
}

Future<void> _tapKey(WidgetTester tester, String key) async {
  final finder = find.byKey(ValueKey(key));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a program with no percentage sets starts without asking', (tester) async {
    final notifier = _SavingPersonalBestsNotifier([]);
    final results = await _pump(
      tester,
      program: _program([_lift('a', 'row', 'Barbell Row', 'absolute')]),
      notifier: notifier,
    );

    expect(find.text('Check your maxes'), findsNothing);
    expect(results, [true]);
  });

  testWidgets('every max up to date: starts without asking', (tester) async {
    final notifier = _SavingPersonalBestsNotifier([_pb('squat', 'Back Squat', 140, DateTime.now())]);
    final results = await _pump(tester, program: _program([_squat]), notifier: notifier);

    expect(find.text('Check your maxes'), findsNothing);
    expect(results, [true]);
    expect(notifier.saved, isEmpty);
  });

  testWidgets('a stale max asks; Yes saves it again as a current max', (tester) async {
    final notifier = _SavingPersonalBestsNotifier([_oldSquat]);
    final results = await _pump(tester, program: _program([_squat]), notifier: notifier);

    expect(find.text('Check your maxes'), findsOneWidget);
    expect(find.textContaining('Set Mar 12, 2024'), findsOneWidget);
    expect(find.text('Start program (0 of 1 checked)'), findsOneWidget);

    await _tapKey(tester, 'max_check_yes_squat');
    expect(find.text('Keeping 140 kg, checked today'), findsOneWidget);
    expect(find.text('Start program'), findsOneWidget);

    await _tapKey(tester, 'max_check_start');
    expect(results, [true]);
    expect(notifier.saved.single, (exerciseId: 'squat', weightKg: 140.0, reps: 1, kind: MaxKind.current));
  });

  testWidgets('Not sure saves 90% of the old max', (tester) async {
    final notifier = _SavingPersonalBestsNotifier([_oldSquat]);
    await _pump(tester, program: _program([_squat]), notifier: notifier);

    await _tapKey(tester, 'max_check_not_sure_squat');
    expect(find.textContaining('126 kg', findRichText: true), findsOneWidget);

    await _tapKey(tester, 'max_check_start');
    expect(notifier.saved.single.weightKg, closeTo(126, 0.001));
    expect(notifier.saved.single.kind, MaxKind.fromWorkout);
  });

  testWidgets("Enter today's saves what was entered", (tester) async {
    final notifier = _SavingPersonalBestsNotifier([_oldSquat]);
    await _pump(tester, program: _program([_squat]), notifier: notifier);

    await _tapKey(tester, 'max_check_enter_squat');
    expect(find.text('Use this max'), findsOneWidget);
    await tester.enterText(
      find.descendant(of: find.byKey(const Key('update_max_weight')), matching: find.byType(TextField)),
      '120',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use this max'));
    await tester.pumpAndSettle();
    expect(find.textContaining('120 kg × 1', findRichText: true), findsOneWidget);

    await _tapKey(tester, 'max_check_start');
    expect(notifier.saved.single, (exerciseId: 'squat', weightKg: 120.0, reps: 1, kind: MaxKind.current));
  });

  testWidgets('no max: Set later saves nothing, and the up-to-date lifts are named', (tester) async {
    final notifier = _SavingPersonalBestsNotifier([_pb('squat', 'Back Squat', 140, DateTime.now())]);
    final results = await _pump(tester, program: _program([_squat, _cj]), notifier: notifier);

    expect(find.text('No max yet'), findsOneWidget);
    expect(find.text("Back Squat is up to date, so it isn't listed."), findsOneWidget);

    await _tapKey(tester, 'max_check_later_cj');
    expect(find.textContaining('Set later'), findsOneWidget);
    await _tapKey(tester, 'max_check_start');

    expect(results, [true]);
    expect(notifier.saved, isEmpty);
  });

  testWidgets('dismissing the check-in saves nothing and does not start', (tester) async {
    final notifier = _SavingPersonalBestsNotifier([_oldSquat]);
    final results = await _pump(tester, program: _program([_squat]), notifier: notifier);

    await _tapKey(tester, 'max_check_yes_squat');
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    expect(results, [false]);
    expect(notifier.saved, isEmpty);
  });

  testWidgets('Skip and start saves nothing', (tester) async {
    final notifier = _SavingPersonalBestsNotifier([_oldSquat]);
    final results = await _pump(tester, program: _program([_squat]), notifier: notifier);

    await _tapKey(tester, 'max_check_yes_squat');
    await _tapKey(tester, 'max_check_skip');

    expect(results, [true]);
    expect(notifier.saved, isEmpty);
  });

  testWidgets("someone else's program: lifts match by name, and a new max goes on the lifter's own exercise",
      (tester) async {
    final notifier = _SavingPersonalBestsNotifier([_pb('my-squat', 'Back Squat', 140, DateTime(2024, 3, 12))]);
    final exercises = _StubExercisesNotifier();
    await _pump(
      tester,
      program: _program([
        _lift('a', 'their-squat', 'Back Squat', 'percentage'),
        _lift('b', 'their-cj', 'Clean and Jerk', 'percentage'),
      ]),
      notifier: notifier,
      exercises: exercises,
      foreign: true,
    );

    await _tapKey(tester, 'max_check_yes_their-squat');
    await _tapKey(tester, 'max_check_enter_their-cj');
    await tester.enterText(
      find.descendant(of: find.byKey(const Key('update_max_weight')), matching: find.byType(TextField)),
      '100',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use this max'));
    await tester.pumpAndSettle();
    await _tapKey(tester, 'max_check_start');

    expect(notifier.saved.map((s) => s.exerciseId), ['my-squat', 'mine-clean and jerk']);
    expect(exercises.ensured, ['Clean and Jerk']);
  });
}
