import 'package:flutter_test/flutter_test.dart';
import 'package:nomorex/core/utils/one_rep_max_formula.dart';
import 'package:nomorex/features/personal_bests/models/personal_best.dart';
import 'package:nomorex/features/programs/models/program.dart';
import 'package:nomorex/features/programs/models/program_day.dart';
import 'package:nomorex/features/programs/models/program_exercise.dart';
import 'package:nomorex/features/programs/models/program_set.dart';
import 'package:nomorex/features/programs/models/program_week.dart';
import 'package:nomorex/features/programs/utils/max_check_in.dart';

import '../support/program_fixtures.dart';

ProgramSet _set(String id, String mode, {String? basisId, String? basisName}) => ProgramSet(
      id: id,
      programExerciseId: 'pe',
      position: 0,
      weightMode: mode,
      percentage: mode == 'percentage' ? 75 : null,
      absoluteWeightKg: mode == 'absolute' ? 60 : null,
      basisExerciseId: basisId,
      basisExerciseName: basisName,
    );

ProgramExercise _exercise(String id, String exerciseId, String name, List<ProgramSet> sets) => ProgramExercise(
      id: id,
      programDayId: 'd',
      exerciseId: exerciseId,
      exerciseName: name,
      position: 0,
      sets: sets,
    );

Program _program(List<List<ProgramExercise>> weeks) => Program(
      id: 'p1',
      userId: 'u1',
      name: 'Squat Block',
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
      weeks: [
        for (final (i, exercises) in weeks.indexed)
          ProgramWeek(
            id: 'w$i',
            programId: 'p1',
            weekNumber: i + 1,
            position: i,
            days: [
              ProgramDay(
                id: 'd$i',
                programWeekId: 'w$i',
                dayNumber: 1,
                title: 'Day 1',
                position: i,
                sessions: soloSession('d$i', exercises),
              ),
            ],
          ),
      ],
    );

PersonalBest _pb(String exerciseId, String name, double kg, DateTime date, {int reps = 1}) => PersonalBest(
      id: '$exerciseId-$kg',
      userId: 'u1',
      exerciseId: exerciseId,
      exerciseName: name,
      weightKg: kg,
      reps: reps,
      date: date,
      updatedAt: date,
    );

void main() {
  group('programBasisLifts', () {
    test('takes percentage sets only, across every week, once each', () {
      final lifts = programBasisLifts(_program([
        [
          _exercise('a', 'squat', 'Back Squat', [_set('1', 'percentage'), _set('2', 'percentage')]),
          _exercise('b', 'row', 'Barbell Row', [_set('3', 'absolute'), _set('4', 'open'), _set('5', 'none')]),
        ],
        [
          _exercise('c', 'squat', 'Back Squat', [_set('6', 'percentage')]),
          _exercise('d', 'bench', 'Bench Press', [_set('7', 'percentage')]),
        ],
      ]));

      expect(lifts.map((l) => l.name), ['Back Squat', 'Bench Press']);
    });

    test('a set with another basis lift asks about that lift, not its own', () {
      final lifts = programBasisLifts(_program([
        [
          _exercise('a', 'front', 'Front Squat', [
            _set('1', 'percentage', basisId: 'cj', basisName: 'Clean and Jerk'),
          ]),
        ],
      ]));

      expect(lifts.single, (id: 'cj', name: 'Clean and Jerk'));
    });
  });

  group('maxCheckIn', () {
    final now = DateTime(2026, 12, 7);
    const lifts = <BasisLift>[
      (id: 'squat', name: 'Back Squat'),
      (id: 'snatch', name: 'Snatch'),
      (id: 'cj', name: 'Clean and Jerk'),
      (id: 'bench', name: 'Bench Press'),
    ];

    test('asks about stale and missing maxes and lists the recent ones as up to date', () {
      final checkIn = maxCheckIn(
        lifts: lifts,
        entries: [
          _pb('squat', 'Back Squat', 140, DateTime(2024, 3, 12)),
          _pb('snatch', 'Snatch', 84, DateTime(2026, 11, 20)),
          _pb('bench', 'Bench Press', 100, DateTime(2026, 9, 14)),
        ],
        formula: OneRepMaxFormula.brzycki,
        now: now,
      );

      expect(checkIn.items.map((i) => (i.lift.name, i.hasMax)), [
        ('Back Squat', true),
        ('Clean and Jerk', false),
      ]);
      // 85 days old is past the 12 weeks; 84 is not.
      expect(checkIn.upToDate, ['Snatch', 'Bench Press']);
    });

    test("matches the lifter's entries by name when the ids are someone else's", () {
      final checkIn = maxCheckIn(
        lifts: const [(id: 'their-squat', name: 'Back Squat')],
        entries: [_pb('my-squat', 'back  squat', 140, DateTime(2024, 3, 12))],
        formula: OneRepMaxFormula.brzycki,
        now: now,
      );

      expect(checkIn.items.single.maxes!.entry.exerciseId, 'my-squat');
    });

    test('a max found only under another name counts as up to date', () {
      final checkIn = maxCheckIn(
        lifts: const [(id: 'x', name: 'C&J')],
        entries: const [],
        formula: OneRepMaxFormula.brzycki,
        now: now,
        hasMaxByName: (name) => name == 'C&J',
      );

      expect(checkIn.isEmpty, isTrue);
      expect(checkIn.upToDate, ['C&J']);
    });
  });

  group('maxToSave', () {
    final stale = MaxCheckItem(
      lift: (id: 'squat', name: 'Back Squat'),
      maxes: maxCheckIn(
        lifts: const [(id: 'squat', name: 'Back Squat')],
        entries: [_pb('squat', 'Back Squat', 100, DateTime(2024, 3, 12), reps: 5)],
        formula: OneRepMaxFormula.brzycki,
        now: DateTime(2026, 12, 7),
      ).items.single.maxes,
    );
    const missing = MaxCheckItem(lift: (id: 'cj', name: 'Clean and Jerk'));

    test('Yes saves the same entry again', () {
      expect(maxToSave(stale, const MaxKeep()), (weightKg: 100.0, reps: 5));
    });

    test('Not sure saves 90% of the current max as a single', () {
      // Brzycki estimates about 112.5 from 100 × 5; 90% of that.
      final save = maxToSave(stale, const MaxNotSure())!;
      expect(save.weightKg, closeTo(101.25, 0.05));
      expect(save.reps, 1);
    });

    test('an entered max saves as entered; Set later saves nothing', () {
      expect(maxToSave(missing, const MaxEntered(weightKg: 90, reps: 2)), (weightKg: 90.0, reps: 2));
      expect(maxToSave(missing, const MaxLater()), isNull);
      expect(maxToSave(missing, const MaxNotSure()), isNull);
    });
  });
}
