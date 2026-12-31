import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import '../models/personal_best.dart';
import '../providers/max_suggestion_keeps_provider.dart';
import '../providers/personal_bests_provider.dart';
import '../widgets/finish_max_suggestions.dart';
import 'current_max.dart';
import 'finish_milestones.dart';

/// Saves the PRs a workout holds and the suggested maxes answered with it
/// (#234, #249), after the workout itself: saved first, a new max would
/// change the loads the save resolves this session's unlogged percentage sets
/// from. Each answered lift is then marked answered, dated after the workout
/// finished, so the Maxes view doesn't ask about the same sets again. The
/// workout is already saved, so a failure here only says so.
///
/// [milestones] go first. A PR is saved whatever was answered: "Keep" and no
/// answer only leave the current max alone.
///
/// Everything is dated [finishedAt], so a PR from a workout finished for
/// yesterday is yesterday's; a max the lifter chose counts from today.
///
/// Returns the lifts whose current max was answered.
Future<Set<String>> saveFinishAnswers(
  WidgetRef ref,
  ScaffoldMessengerState messenger, {
  required List<FinishMilestone> milestones,
  required Map<String, MilestoneAnswer> milestoneAnswers,
  required List<FinishMaxAnswer> maxAnswers,
  required DateTime finishedAt,
}) async {
  final answered = <String>{};
  final covered = {for (final m in milestones) if (m.isPr || m.asksForMax) m.maxExerciseId};
  final notifier = ref.read(personalBestsProvider.notifier);
  final keeps = ref.read(maxSuggestionKeepsProvider.notifier);
  final unsaved = <String>[];

  for (final m in milestones) {
    final answer = m.asksForMax ? milestoneAnswers[m.key] : null;
    if (answer != null) answered.add(m.maxExerciseId);
    try {
      final use = answer is MilestoneUse;
      if (m.isPr || use) {
        await notifier.addPr(
          exerciseId: m.maxExerciseId,
          weightKg: m.weightKg,
          reps: m.reps,
          date: finishedAt,
          setsCurrentMax: use,
          currentMaxOn: use ? currentMaxOnFor(finishedAt) : null,
          sourceWorkoutSetId: m.setId,
        );
      }
      if (answer case MilestoneEntered(:final weightKg, :final reps)) {
        await notifier.addPr(
          exerciseId: m.maxExerciseId,
          weightKg: weightKg,
          reps: reps,
          date: finishedAt,
          currentMaxOn: currentMaxOnFor(finishedAt),
          kind: MaxKind.current,
        );
      }
      if (answer != null) await keeps.keep(m.maxExerciseId, DateTime.now());
    } catch (e, st) {
      await Sentry.captureException(e, stackTrace: st);
      unsaved.add(m.isPr ? '${m.exerciseName} PR' : '${m.exerciseName} max');
    }
  }
  for (final answer in maxAnswers) {
    if (covered.contains(answer.exerciseId)) continue;
    answered.add(answer.exerciseId);
    try {
      await answer.save?.call(notifier, finishedAt);
      await keeps.keep(answer.exerciseId, DateTime.now());
    } catch (e, st) {
      await Sentry.captureException(e, stackTrace: st);
      unsaved.add('new max');
    }
  }
  if (unsaved.isNotEmpty) {
    messenger.showSnackBar(
      SnackBar(content: Text("Workout saved, but your ${unsaved.join(', ')} wasn't. Add it from Maxes.")),
    );
  }
  return answered;
}
