import 'package:flutter_test/flutter_test.dart';
import 'package:nomorex/core/utils/one_rep_max_formula.dart';
import 'package:nomorex/core/utils/weight_converter.dart';
import 'package:nomorex/features/personal_bests/models/personal_best.dart';
import 'package:nomorex/features/personal_bests/utils/current_max.dart';
import 'package:nomorex/features/personal_bests/utils/max_evidence.dart';
import 'package:nomorex/features/personal_bests/widgets/max_suggestion_card.dart';
import 'package:nomorex/features/workouts/models/workout.dart';
import 'package:nomorex/features/workouts/models/workout_exercise.dart';
import 'package:nomorex/features/workouts/models/workout_set.dart';

const _brzycki = OneRepMaxFormula.brzycki;
final _now = DateTime(2026, 12, 7, 12);

WorkoutSet _set(
  String id, {
  required double kg,
  required int reps,
  int target = 3,
  double? rpe,
  bool logged = true,
  SetStatus status = SetStatus.done,
}) =>
    WorkoutSet(
      id: id,
      workoutExerciseId: 'we',
      position: 0,
      weightMode: 'absolute',
      targetReps: target,
      status: status,
      loggedAt: logged ? DateTime(2026, 11, 28) : null,
      actualWeightKg: kg,
      actualReps: reps,
      actualRpe: rpe,
    );

Workout _workout(DateTime finishedAt, List<WorkoutSet> sets, {String exerciseId = 'squat', String name = 'Back Squat'}) =>
    Workout(
      id: 'w-${finishedAt.toIso8601String()}',
      userId: 'u1',
      title: 'Squats',
      date: finishedAt,
      updatedAt: finishedAt,
      workoutGroupId: 'g',
      finishedAt: finishedAt,
      exercises: [
        WorkoutExercise(id: 'we', workoutId: 'w', exerciseId: exerciseId, exerciseName: name, position: 0, sets: sets),
      ],
    );

MaxEvidence _evidence(WorkoutSet set) => evidenceFromSet(set, at: _now, formula: _brzycki)!;

void main() {
  group('evidenceFromSet', () {
    test('a logged miss estimates from the reps done', () {
      final e = _evidence(_set('a', kg: 100, reps: 2));
      expect(e.kind, EvidenceKind.missed);
      expect(e.estimateKg, closeTo(estimateOneRepMaxKg(weightKg: 100, reps: 2, formula: _brzycki)!, 0.001));
    });

    test('an effort-rated set estimates from reps done plus reps left', () {
      final e = _evidence(_set('a', kg: 100, reps: 3, rpe: 9));
      expect(e.kind, EvidenceKind.effort);
      expect(e.estimateKg, closeTo(estimateOneRepMaxKg(weightKg: 100, reps: 4, formula: _brzycki)!, 0.001));
    });

    test('a single at RPE 10 is the max itself', () {
      expect(_evidence(_set('a', kg: 140, reps: 1, target: 1, rpe: 10)).estimateKg, 140);
    });

    test('any other done set is only a minimum, and so is "3 or more" left', () {
      expect(_evidence(_set('a', kg: 100, reps: 3)).kind, EvidenceKind.minimum);
      final easy = _evidence(_set('b', kg: 100, reps: 3, rpe: 7));
      expect(easy.kind, EvidenceKind.minimum);
      expect(easy.estimateKg, closeTo(estimateOneRepMaxKg(weightKg: 100, reps: 6, formula: _brzycki)!, 0.001));
    });

    test('a short set nobody logged is a minimum, not a miss', () {
      expect(_evidence(_set('a', kg: 100, reps: 2, logged: false)).kind, EvidenceKind.minimum);
    });

    test('skipped, unweighted and high-rep sets say nothing', () {
      expect(evidenceFromSet(_set('a', kg: 100, reps: 3, status: SetStatus.skipped), at: _now, formula: _brzycki), isNull);
      expect(evidenceFromSet(_set('b', kg: 0, reps: 3), at: _now, formula: _brzycki), isNull);
      expect(evidenceFromSet(_set('c', kg: 60, reps: 12, target: 12), at: _now, formula: _brzycki), isNull);
    });
  });

  group('suggestMax', () {
    test('missing the third rep of 3 at 225 lbs with a 315 max suggests about 230', () {
      final miss = _evidence(_set('a', kg: lbsToKg(225), reps: 2));
      final s = suggestMax(currentKg: lbsToKg(315), evidence: [miss])!;

      expect(s.lower, isTrue);
      expect(suggestionNumber(roundSuggestedMaxKg(s.kg, 'lbs'), 'lbs'), '231');
      expect(s.sourceSetId, 'a');
      expect(evidenceLine(s.evidence.single, 'lbs'), '2 of 3 at 225 lbs\u00A0≈\u00A0231');
    });

    test('lower is the median of the estimates below the max', () {
      final s = suggestMax(currentKg: 140, evidence: [
        _evidence(_set('a', kg: 100, reps: 2)), // ≈ 102.9
        _evidence(_set('b', kg: 100, reps: 3, rpe: 10)), // ≈ 105.9
        _evidence(_set('c', kg: 100, reps: 3, rpe: 9)), // ≈ 109.1
      ])!;
      expect(s.kg, closeTo(estimateOneRepMaxKg(weightKg: 100, reps: 3, formula: _brzycki)!, 0.001));
      expect(s.evidence.map((e) => e.setId), ['a', 'b', 'c']);
      expect(s.sourceSetId, 'a');
    });

    test('within 5% of the current max: nothing to suggest', () {
      // ≈ 102.9, under 5% below a 107 max.
      expect(suggestMax(currentKg: 107, evidence: [_evidence(_set('a', kg: 100, reps: 2))]), isNull);
      // and over 5% below a 109 max.
      expect(suggestMax(currentKg: 109, evidence: [_evidence(_set('a', kg: 100, reps: 2))]), isNotNull);
    });

    test('completed sets alone never lower it', () {
      expect(suggestMax(currentKg: 140, evidence: [_evidence(_set('a', kg: 100, reps: 3))]), isNull);
    });

    test('a minimum above the max suggests higher', () {
      final s = suggestMax(currentKg: 100, evidence: [
        _evidence(_set('a', kg: 100, reps: 5, target: 5)), // ≥ 112.5
        _evidence(_set('b', kg: 95, reps: 3)),
      ])!;
      expect(s.lower, isFalse);
      expect(s.kg, closeTo(estimateOneRepMaxKg(weightKg: 100, reps: 5, formula: _brzycki)!, 0.001));
      expect(s.evidence.single.setId, 'a');
    });

    test('a lower suggestion never goes under what a completed set showed', () {
      final s = suggestMax(currentKg: 140, evidence: [
        _evidence(_set('a', kg: 100, reps: 2)), // ≈ 102.9
        _evidence(_set('b', kg: 105, reps: 3)), // ≥ 111.2
      ])!;
      expect(s.kg, closeTo(estimateOneRepMaxKg(weightKg: 105, reps: 3, formula: _brzycki)!, 0.001));
    });

    test('no evidence: nothing', () {
      expect(suggestMax(currentKg: 140, evidence: const []), isNull);
    });
  });

  group('liftSuggestion', () {
    final max = PersonalBest(
      id: 'pb',
      userId: 'u1',
      exerciseId: 'squat',
      exerciseName: 'Back Squat',
      weightKg: 140,
      reps: 1,
      date: DateTime(2026, 10, 1),
      updatedAt: DateTime(2026, 10, 1),
      kind: MaxKind.current,
    );
    final maxes = liftMaxes([max], _brzycki)!;
    MaxSuggestion? suggest(List<Workout> workouts, {DateTime? keptAt}) => liftSuggestion(
          maxes: maxes,
          workouts: workouts,
          exerciseId: 'squat',
          exerciseName: 'Back Squat',
          formula: _brzycki,
          now: _now,
          keptAt: keptAt,
        );
    final miss = [_set('a', kg: 100, reps: 2)];

    test('reads sets done after the max was set', () {
      expect(suggest([_workout(DateTime(2026, 11, 28), miss)])?.kg, isNotNull);
    });

    test('ignores sets from before the max was set or before the lifter kept it', () {
      expect(suggest([_workout(DateTime(2026, 9, 28), miss)]), isNull);
      expect(suggest([_workout(DateTime(2026, 11, 28), miss)], keptAt: DateTime(2026, 11, 29)), isNull);
    });

    test('matches the lift by name when the exercise ids differ', () {
      expect(suggest([_workout(DateTime(2026, 11, 28), miss, exerciseId: 'other', name: 'back squat')]), isNotNull);
      expect(suggest([_workout(DateTime(2026, 11, 28), miss, exerciseId: 'other', name: 'Front Squat')]), isNull);
    });
  });
}
