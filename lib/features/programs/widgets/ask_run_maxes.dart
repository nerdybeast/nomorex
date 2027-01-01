import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import '../../../core/utils/one_rep_max_formula.dart';
import '../../../core/utils/weight_converter.dart';
import '../../personal_bests/models/personal_best.dart';
import '../../personal_bests/providers/max_suggestion_keeps_provider.dart';
import '../../personal_bests/providers/personal_bests_provider.dart';
import '../../personal_bests/utils/current_max.dart';
import '../../profile/providers/profile_provider.dart';
import '../../workouts/providers/finished_workouts_provider.dart';
import '../../workouts/providers/workout_detail_provider.dart';
import '../utils/run_max_prompt.dart';
import 'run_max_prompt_sheet.dart';

/// After a run session is saved (#235): asks, one lift at a time, whether
/// to change a basis lift's current max for the rest of the program when
/// its latest sessions in the run keep coming in hard (or easy). Lifts
/// already [answered] on the screen that saved it are left out. Never stops
/// that screen from closing: anything that fails to load just asks nothing.
Future<void> askRunMaxes(
  BuildContext context,
  WidgetRef ref, {
  required String workoutId,
  required DateTime finishedAt,
  required Set<String> answered,
}) async {
  final keepsNotifier = ref.read(maxSuggestionKeepsProvider.notifier);
  final notifier = ref.read(personalBestsProvider.notifier);
  final List<RunMaxPrompt> prompts;
  final String programName;
  final OneRepMaxFormula formula;
  try {
    final session = await ref.read(workoutDetailProvider(workoutId).future);
    if (session.programInstanceId == null) return;
    final finished = await ref.read(maxEvidenceWorkoutsProvider.future);
    // The workout's own query doesn't name the program; the history's does.
    programName = session.programName ??
        finished.where((w) => w.programInstanceId == session.programInstanceId).firstOrNull?.programName ??
        'This program';
    formula = ref.read(oneRepMaxFormulaProvider);
    prompts = runMaxPrompts(
      session: session,
      finished: finished,
      entries: await ref.read(personalBestsProvider.future),
      formula: formula,
      now: DateTime.now(),
      keeps: await ref.read(maxSuggestionKeepsProvider.future),
      skip: answered,
    );
  } catch (e, st) {
    await Sentry.captureException(e, stackTrace: st);
    return;
  }
  final unit = ref.read(unitPreferenceProvider);
  for (final prompt in prompts) {
    if (!context.mounted) return;
    final answer = await showRunMaxPrompt(
      context,
      prompt: prompt,
      programName: programName,
      unit: unit,
    );
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final saved = switch (answer) {
        RunMaxUse(:final weightKg) => await notifier.acceptSuggestedMax(
            exerciseId: prompt.exerciseId,
            weightKg: weightKg,
            sourceWorkoutSetId: prompt.suggestion.sourceSetId,
            date: finishedAt,
          ),
        RunMaxEntered(:final weightKg, :final reps) => await notifier.addPr(
            exerciseId: prompt.exerciseId,
            weightKg: weightKg,
            reps: reps,
            date: finishedAt,
            currentMaxOn: currentMaxOnFor(finishedAt),
            kind: MaxKind.current,
          ),
        RunMaxKeep() => null,
      };
      await keepsNotifier.keep(prompt.exerciseId, DateTime.now());
      if (answer is RunMaxKeep) continue;
      final kg = switch (answer) {
        RunMaxUse(:final weightKg) => weightKg,
        RunMaxEntered(:final weightKg) => weightKg,
        RunMaxKeep() => 0.0,
      };
      messenger.showSnackBar(
        SnackBar(
          content: Text('${prompt.exerciseName} max set to ${formatWeightForPreference(kg, unit)} for the rest of $programName'),
          persist: false,
          action: saved == null ? null : SnackBarAction(label: 'Undo', onPressed: () => notifier.deletePr(saved)),
        ),
      );
    } catch (e, st) {
      await Sentry.captureException(e, stackTrace: st);
      messenger.showSnackBar(
        const SnackBar(content: Text("Workout saved, but your new max wasn't. Update it from Maxes.")),
      );
    }
  }
}
