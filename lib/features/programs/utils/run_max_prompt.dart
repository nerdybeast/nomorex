import '../../../core/utils/exercise_name.dart';
import '../../../core/utils/one_rep_max_formula.dart';
import '../../personal_bests/models/personal_best.dart';
import '../../personal_bests/utils/current_max.dart';
import '../../personal_bests/utils/max_evidence.dart';
import '../../personal_bests/utils/recent_prs.dart';
import '../../workouts/models/workout.dart';
import '../../workouts/models/workout_set.dart';

/// How many of a lift's latest sessions in a run are read for a pattern.
const int kRunPromptSessions = 3;

/// How many of them must agree before a run asks.
const int kRunPromptAgree = 2;

/// How a session of a lift went, read from its sets.
enum SessionFeel {
  /// A set came up short, or was answered "None" left (RPE 10).
  hard,

  /// A rated set came in at least 2 RPE under its target.
  easy,

  /// Neither.
  normal,
}

/// How [sets] went: hard beats easy when a session had both.
SessionFeel sessionFeel(Iterable<WorkoutSet> sets) {
  var easy = false;
  for (final set in sets) {
    if (!set.isDone || !set.measure.isReps) continue;
    final reps = set.actualReps;
    final rpe = set.actualRpe;
    final missed = set.loggedAt != null && reps != null && set.targetReps != null && reps < set.targetReps!;
    if (missed || (rpe != null && rpe >= 10)) return SessionFeel.hard;
    final target = set.rpeMax ?? set.rpeMin;
    if (rpe != null && target != null && rpe <= target - 2) easy = true;
  }
  return easy ? SessionFeel.easy : SessionFeel.normal;
}

/// One session behind a run prompt, for its list: the workout, how it felt
/// and the set that shows it best.
class RunSession {
  const RunSession({required this.workout, required this.at, required this.feel, this.telling});

  final Workout workout;
  final DateTime at;
  final SessionFeel feel;

  /// The set that shows [feel]: a miss or "None" for hard, the easiest rated
  /// set for easy.
  final WorkoutSet? telling;
}

/// A suggestion to change a basis lift's current max for the rest of a
/// program run (#235).
class RunMaxPrompt {
  const RunMaxPrompt({
    required this.exerciseId,
    required this.exerciseName,
    required this.maxes,
    required this.suggestion,
    required this.sessions,
  });

  /// The lifter's exercise the current max is on.
  final String exerciseId;
  final String exerciseName;
  final LiftMaxes maxes;
  final MaxSuggestion suggestion;

  /// The lift's latest sessions in the run, newest first.
  final List<RunSession> sessions;

  bool get lower => suggestion.lower;

  /// How many of [sessions] point the way [suggestion] does.
  int get agreeing => sessions.where((s) => s.feel == (lower ? SessionFeel.hard : SessionFeel.easy)).length;
}

/// What a run should ask after [session] (just finished, so read as done
/// [now]) was saved: for each lift that [session] programs by a percentage
/// of its own max, whether at least [kRunPromptAgree] of its latest
/// [kRunPromptSessions] sessions in the run were hard (or easy), and the
/// sets in them point to a max more than 5% away in the same direction.
///
/// Only the lift's own sets say anything about its max, so a set based on
/// another lift's max ("Front Squat at 75% of Clean and Jerk") doesn't ask
/// about either. [finished] is every finished workout (other runs' are left
/// out); [keeps] and [skip] (lifts already answered on the Finish screen)
/// work as on the Maxes view.
List<RunMaxPrompt> runMaxPrompts({
  required Workout session,
  required List<Workout> finished,
  required List<PersonalBest> entries,
  required OneRepMaxFormula formula,
  required DateTime now,
  Map<String, DateTime> keeps = const {},
  Set<String> skip = const {},
}) {
  final runId = session.programInstanceId;
  if (runId == null) return const [];
  final earlier = finished.where((w) => w.programInstanceId == runId && w.id != session.id).toList()
    ..sort((a, b) => (b.finishedAt ?? b.date).compareTo(a.finishedAt ?? a.date));

  final prompts = <RunMaxPrompt>[];
  final asked = <String>{};
  for (final exercise in session.exercises) {
    final ownBasis = exercise.sets.any((s) => s.weightMode == 'percentage' && (s.basisExerciseId ?? exercise.exerciseId) == exercise.exerciseId);
    if (!ownBasis || skip.contains(exercise.exerciseId) || !asked.add(exercise.exerciseId)) continue;

    final name = normalizeExerciseName(exercise.exerciseName);
    bool sameLift(String id, String n) => id == exercise.exerciseId || normalizeExerciseName(n) == name;
    final own = entries.where((e) => sameLift(e.exerciseId, e.exerciseName)).toList();
    final maxes = liftMaxes(own, formula);
    if (maxes == null) continue;
    final cutoff = evidenceCutoff(maxes, keeps[maxes.entry.exerciseId] ?? keeps[exercise.exerciseId]);

    // The lift's sessions in the run since the max was set, newest first.
    final sessions = <RunSession>[];
    // The session finishes at the time the lifter gave it, which can be
    // before one that's already saved.
    final dated = [(session, session.finishedAt ?? now), for (final w in earlier) (w, w.finishedAt ?? w.date)]
      ..sort((a, b) => b.$2.compareTo(a.$2));
    for (final (workout, at) in dated) {
      if (sessions.length == kRunPromptSessions) break;
      if (!at.isAfter(cutoff)) continue;
      final sets = [
        for (final e in workout.exercises)
          if (sameLift(e.exerciseId, e.exerciseName)) ...e.sets,
      ];
      if (sets.where((s) => s.isDone).isEmpty) continue;
      final feel = sessionFeel(sets);
      sessions.add(RunSession(workout: workout, at: at, feel: feel, telling: _telling(sets, feel)));
    }
    final hard = sessions.where((s) => s.feel == SessionFeel.hard).length;
    final easy = sessions.where((s) => s.feel == SessionFeel.easy).length;
    if (hard < kRunPromptAgree && easy < kRunPromptAgree) continue;

    final evidence = [
      for (final s in sessions)
        ...liftEvidence(
          [s.workout],
          exerciseId: exercise.exerciseId,
          exerciseName: exercise.exerciseName,
          formula: formula,
          now: now,
          live: identical(s.workout, session) && session.finishedAt == null,
        ),
    ];
    final suggestion = suggestMax(currentKg: maxes.max.kg, evidence: evidence);
    if (suggestion == null || suggestion.lower != (hard >= kRunPromptAgree)) continue;
    prompts.add(RunMaxPrompt(
      exerciseId: maxes.entry.exerciseId,
      exerciseName: exercise.exerciseName,
      maxes: maxes,
      suggestion: suggestion,
      sessions: sessions,
    ));
  }
  return prompts;
}

WorkoutSet? _telling(List<WorkoutSet> sets, SessionFeel feel) {
  final done = sets.where((s) => s.isDone && s.measure.isReps).toList();
  switch (feel) {
    case SessionFeel.hard:
      return done.firstWhere(
        (s) => (s.loggedAt != null && s.actualReps != null && s.targetReps != null && s.actualReps! < s.targetReps!) ||
            (s.actualRpe ?? 0) >= 10,
      );
    case SessionFeel.easy:
      final rated = done.where((s) => s.actualRpe != null).toList()
        ..sort((a, b) => a.actualRpe!.compareTo(b.actualRpe!));
      return rated.isEmpty ? null : rated.first;
    case SessionFeel.normal:
      return done.isEmpty ? null : done.last;
  }
}

/// A current max a program run set (#235): an entry (an estimate, or a PR
/// used as the current max)
/// taken from a set in one of the run's workouts, while it's still the
/// lift's current max, with the max it replaced.
class RunMaxChange {
  const RunMaxChange({required this.entry, required this.kg, this.wasKg});

  final PersonalBest entry;

  /// The new current max.
  final double kg;

  /// The current max before it, when there was one.
  final double? wasKg;

  bool get lowered => wasKg != null && kg < wasKg!;
}

/// The current maxes set from [runId]'s sets, one per lift, for the run
/// screen's note: only those still current, since a later change makes the
/// note out of date.
List<RunMaxChange> runMaxChanges({
  required String runId,
  required List<Workout> finished,
  required List<PersonalBest> entries,
  required OneRepMaxFormula formula,
}) {
  final runSets = {
    for (final w in finished)
      if (w.programInstanceId == runId)
        for (final e in w.exercises)
          for (final s in e.sets) s.id,
  };
  if (runSets.isEmpty) return const [];
  final byLift = <String, List<PersonalBest>>{};
  for (final e in entries) {
    byLift.putIfAbsent(normalizeExerciseName(e.exerciseName), () => []).add(e);
  }
  final changes = <RunMaxChange>[];
  for (final lift in byLift.values) {
    final current = liftMaxes(lift, formula);
    if (current == null) continue;
    final entry = current.entry;
    if (!runSets.contains(entry.sourceWorkoutSetId)) continue;
    final before = liftMaxes([for (final e in lift) if (e.id != entry.id && compareByCurrentMax(e, entry) > 0) e], formula);
    changes.add(RunMaxChange(entry: entry, kg: current.max.kg, wasKg: before?.max.kg));
  }
  changes.sort((a, b) => a.entry.exerciseName.compareTo(b.entry.exerciseName));
  return changes;
}
