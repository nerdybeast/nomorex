import '../../../core/utils/exercise_name.dart';
import '../../../core/utils/one_rep_max_formula.dart';
import '../../../shared/models/one_rep_max.dart';
import '../../workouts/models/workout.dart';
import '../../workouts/models/workout_set.dart';
import '../../workouts/utils/set_result.dart';
import '../models/personal_best.dart';
import 'current_max.dart';
import 'pr_records.dart';

/// What a workout being finished achieved on one lift (#249).
enum MilestoneKind {
  /// A logged set beat the all-time PR.
  pr,

  /// A set nobody logged would beat it, if it was done as prescribed. Saving
  /// assumes so, but a PR is only claimed once the lifter says so.
  askPr,

  /// The first weight logged for a lift with no PR: saved, but not
  /// celebrated, since there was nothing to beat.
  firstPr,

  /// A logged set beat the current max, or was the best for its reps, without
  /// being a PR.
  best,
}

/// One lift's best moment in a workout being finished. At most one per lift.
class FinishMilestone {
  const FinishMilestone({
    required this.kind,
    required this.exerciseId,
    required this.maxExerciseId,
    required this.exerciseName,
    required this.setId,
    required this.weightKg,
    required this.reps,
    required this.entries,
    required this.pr,
    required this.current,
    required this.newMax,
    this.bestOfReps,
  });

  final MilestoneKind kind;

  /// The workout's exercise, and the one the lifter's entries are on (the
  /// same unless they were matched by name).
  final String exerciseId;
  final String maxExerciseId;
  final String exerciseName;

  final String setId;
  final double weightKg;
  final int reps;

  /// The lift's entries before this workout, its all-time PR and current max.
  final List<PersonalBest> entries;
  final PersonalBest? pr;
  final OneRepMax? current;

  /// The current max the set would give, or null when it wouldn't raise it:
  /// then there's nothing to ask.
  final OneRepMax? newMax;

  /// The set is the heaviest yet for this many reps.
  final int? bestOfReps;

  bool get isPr => kind == MilestoneKind.pr || kind == MilestoneKind.firstPr;
  bool get asksForMax => newMax != null && kind != MilestoneKind.askPr;

  /// Names exactly this lift, so an answer given before the set was changed
  /// no longer counts.
  String get key => '$setId:${weightKg.toStringAsFixed(2)}:$reps';
}

/// The lifter's answer to "use it as your current max?" on a milestone.
sealed class MilestoneAnswer {
  const MilestoneAnswer();
}

class MilestoneUse extends MilestoneAnswer {
  const MilestoneUse();
}

class MilestoneKeep extends MilestoneAnswer {
  const MilestoneKeep();
}

class MilestoneEntered extends MilestoneAnswer {
  const MilestoneEntered(this.weightKg, this.reps);
  final double weightKg;
  final int reps;
}

/// One lift's entries: on the exercise itself or, when there are none, on one
/// of the same name.
List<PersonalBest> liftEntries(List<PersonalBest> entries, {required String exerciseId, required String exerciseName}) {
  final own = entries.where((e) => e.exerciseId == exerciseId).toList();
  if (own.isNotEmpty) return own;
  final name = normalizeExerciseName(exerciseName);
  return entries.where((e) => normalizeExerciseName(e.exerciseName) == name).toList();
}

/// The heaviest set finished at one rep count, for a lift by its normalized
/// name (`best_weights_by_reps`).
typedef RepBest = ({String exerciseName, int reps, double weightKg});

typedef _Lift = ({WorkoutSet set, double kg, int reps, bool logged});

/// The milestones of [workout], in the order its lifts were done. Only
/// reps × load sets count, and only logged ones are celebrated.
///
/// [repBests] is the heaviest set ever finished at each rep count, for "best
/// set of 3 yet"; null while it loads, when nothing is claimed about past
/// sets. [declined] holds the sets the lifter said they didn't get.
List<FinishMilestone> finishMilestones({
  required Workout workout,
  required List<PersonalBest> entries,
  required OneRepMaxFormula formula,
  required Map<String, OneRepMax> byExerciseId,
  required Map<String, OneRepMax> byExerciseName,
  List<RepBest>? repBests,
  Set<String> declined = const {},
}) {
  final out = <FinishMilestone>[];
  final seen = <String>{};
  for (final exercise in workout.exercises) {
    final name = normalizeExerciseName(exercise.exerciseName);
    if (!seen.add(name)) continue;

    final lifts = <_Lift>[
      for (final e in workout.exercises)
        if (normalizeExerciseName(e.exerciseName) == name)
          for (final set in e.sets)
            ?_liftOf(
              set,
              prescribedWeightKgIn(set, e, byExerciseId: byExerciseId, byExerciseName: byExerciseName),
            ),
    ];
    if (lifts.isEmpty) continue;

    final own = liftEntries(entries, exerciseId: exercise.exerciseId, exerciseName: exercise.exerciseName);
    final pr = allTimePr(own);
    final current = liftMaxes(own, formula)?.max;

    OneRepMax? raised(_Lift lift) {
      final max = oneRepMaxOf(lift.kg, lift.reps, formula);
      if (max == null) return null;
      return current == null || max.kg > current.kg + kSameLoadToleranceKg ? max : null;
    }

    FinishMilestone milestone(MilestoneKind kind, _Lift lift, {int? bestOfReps}) => FinishMilestone(
          kind: kind,
          exerciseId: exercise.exerciseId,
          maxExerciseId: own.firstOrNull?.exerciseId ?? exercise.exerciseId,
          exerciseName: exercise.exerciseName,
          setId: lift.set.id,
          weightKg: lift.kg,
          reps: lift.reps,
          entries: own,
          pr: pr,
          current: current,
          newMax: raised(lift),
          bestOfReps: bestOfReps,
        );

    final logged = lifts.where((l) => l.logged).toList();
    final best = _heaviest(logged);
    if (pr == null) {
      if (best != null) out.add(milestone(MilestoneKind.firstPr, best));
      continue;
    }

    // Asked before the logged sets are celebrated only when it would beat
    // those too.
    final assumed = _heaviest(lifts.where((l) => !l.logged && !declined.contains(l.set.id)));
    if (assumed != null && beatsPr(assumed.kg, assumed.reps, pr) && (best == null || _beats(assumed, best))) {
      out.add(milestone(MilestoneKind.askPr, assumed));
      continue;
    }
    if (best == null) continue;
    if (beatsPr(best.kg, best.reps, pr)) {
      out.add(milestone(MilestoneKind.pr, best));
      continue;
    }

    // Strongest first, by the 1RM each points to.
    final byMax = [
      for (final l in logged)
        if (oneRepMaxOf(l.kg, l.reps, formula) case final max?) (lift: l, kg: max.kg),
    ]..sort((a, b) => b.kg.compareTo(a.kg));
    if (byMax.isEmpty) continue;
    bool bestForReps(_Lift l) => repBests != null && _isBestForReps(l, own, repBests, name);
    final top = byMax.first.lift;
    if (raised(top) != null) {
      out.add(milestone(MilestoneKind.best, top, bestOfReps: bestForReps(top) ? top.reps : null));
    } else if (byMax.where((e) => bestForReps(e.lift)).firstOrNull case final found?) {
      out.add(milestone(MilestoneKind.best, found.lift, bestOfReps: found.lift.reps));
    }
  }
  return out;
}

_Lift? _liftOf(WorkoutSet set, double? prescribedKg) {
  if (!set.measure.isReps) return null;
  final r = setResultOf(set, prescribedKg);
  final kg = r.weightKg;
  final reps = r.reps;
  if (r.isSkipped || kg == null || kg <= 0 || reps == null || reps < 1) return null;
  return (set: set, kg: kg, reps: reps, logged: r.kind == SetResultKind.logged);
}

bool _beats(_Lift a, _Lift b) {
  final delta = a.kg - b.kg;
  return delta.abs() < kSameLiftToleranceKg ? a.reps > b.reps : delta > 0;
}

_Lift? _heaviest(Iterable<_Lift> lifts) {
  _Lift? best;
  for (final l in lifts) {
    if (best == null || _beats(l, best)) best = l;
  }
  return best;
}

/// Whether [lift] is heavier than everything done before for at least as many
/// reps. Never true without something to compare it with, or for a single,
/// which is what the PR is for.
bool _isBestForReps(_Lift lift, List<PersonalBest> entries, List<RepBest> repBests, String name) {
  if (lift.reps < 2) return false;
  final before = <double>[
    for (final e in entries)
      if (e.isLifted && e.reps >= lift.reps) e.weightKg,
    for (final b in repBests)
      if (b.exerciseName == name && b.reps >= lift.reps) b.weightKg,
  ];
  return before.isNotEmpty && before.every((kg) => lift.kg - kg >= kSameLiftToleranceKg);
}
