import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/utils/weight_converter.dart';
import '../../../shared/widgets/list_group.dart';
import '../../../shared/widgets/responsive_layout.dart';
import '../../personal_bests/widgets/max_suggestion_card.dart';
import '../../personal_bests/widgets/update_max_sheet.dart';
import '../../workouts/models/workout_set.dart';
import '../utils/run_max_prompt.dart';

/// What the lifter answered to a [RunMaxPrompt].
sealed class RunMaxAnswer {
  const RunMaxAnswer();
}

/// Use the suggested max, rounded as shown.
class RunMaxUse extends RunMaxAnswer {
  const RunMaxUse(this.weightKg);
  final double weightKg;
}

/// A max the lifter typed instead.
class RunMaxEntered extends RunMaxAnswer {
  const RunMaxEntered({required this.weightKg, required this.reps});
  final double weightKg;
  final int reps;
}

/// Keep the current max; also what closing the sheet means, so a dismissed
/// prompt waits for new sets like a kept one.
class RunMaxKeep extends RunMaxAnswer {
  const RunMaxKeep();
}

/// Asks, after a run session is saved, whether to change a basis lift's
/// current max for the rest of the program (#235). A bottom sheet on a phone,
/// a dialog wider.
Future<RunMaxAnswer> showRunMaxPrompt(
  BuildContext context, {
  required RunMaxPrompt prompt,
  required String programName,
  required String unit,
}) async {
  final body = RunMaxPromptBody(prompt: prompt, programName: programName, unit: unit);
  final answer = isMobile(context)
      ? await showModalBottomSheet<RunMaxAnswer>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          showDragHandle: true,
          builder: (_) => body,
        )
      : await showDialog<RunMaxAnswer>(
          context: context,
          builder: (_) => Dialog(
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 520), child: body),
          ),
        );
  return answer ?? const RunMaxKeep();
}

/// The prompt's content: what the sessions show, each session, what changes,
/// then Lower to / Raise to, Enter my own and Keep.
class RunMaxPromptBody extends StatelessWidget {
  const RunMaxPromptBody({
    super.key,
    required this.prompt,
    required this.programName,
    required this.unit,
  });

  final RunMaxPrompt prompt;
  final String programName;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    final palette = tokens.palette;
    final s = prompt.suggestion;
    final kg = roundSuggestedMaxKg(s.kg, unit);
    final current = formatWeightForPreference(s.currentKg, unit);
    final next = formatWeightForPreference(kg, unit);
    final name = prompt.exerciseName;
    final n = prompt.agreeing;
    final total = prompt.sessions.length;
    final title = switch ((prompt.lower, n == total)) {
      (true, true) => '$name has been hard $n sessions running',
      (true, false) => '$name was hard in $n of your last $total sessions',
      (false, true) => '$name has felt easy $n sessions running',
      (false, false) => '$name felt easy in $n of your last $total sessions',
    };
    final small = theme.textTheme.bodySmall?.copyWith(color: palette.fg2);
    final secondary = tokens.secondaryButtonStyle.copyWith(
      minimumSize: const WidgetStatePropertyAll(Size(64, 40)),
      padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 14)),
    );

    return SingleChildScrollView(
      key: const Key('run_max_prompt'),
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(title, style: theme.textTheme.titleLarge),
          const SizedBox(height: 6),
          Text.rich(
            TextSpan(
              style: theme.textTheme.bodyMedium?.copyWith(color: palette.fg1),
              children: [
                TextSpan(text: '$programName works its ${name.toLowerCase()} loads out from your current max of '),
                TextSpan(text: current, style: tokens.weightSm.copyWith(color: palette.fg1)),
                TextSpan(text: '. ${prompt.lower ? 'Lower' : 'Raise'} it to '),
                TextSpan(text: next, style: tokens.weightSm.copyWith(color: palette.fg1)),
                const TextSpan(text: ' for the rest of this program?'),
              ],
            ),
          ),
          const SizedBox(height: 14),
          ListGroup(
            children: [
              for (final session in prompt.sessions)
                GroupableTile(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${session.workout.title} · ${formatShortDate(session.at)}', style: theme.textTheme.titleSmall),
                      const SizedBox(height: 2),
                      Text(_sessionLine(session, unit), style: small),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Only the sessions still to come change. Finished sessions keep their loads'
            '${prompt.lower && prompt.maxes.pr != null ? ', and your all-time PR stays ${formatWeightForPreference(prompt.maxes.pr!.weightKg, unit)}' : ''}.',
            key: const Key('run_max_prompt_scope'),
            style: small,
          ),
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('run_max_prompt_use'),
            onPressed: () => Navigator.pop(context, RunMaxUse(kg)),
            child: Text('${prompt.lower ? 'Lower' : 'Raise'} to $next'),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  key: const Key('run_max_prompt_enter'),
                  style: secondary,
                  onPressed: () async {
                    final entered = await showMaxEntrySheet(
                      context,
                      title: 'Current max for $name',
                      subtitle: "The rest of $programName will use it.",
                      doneLabel: 'Use this max',
                      initialKg: kg,
                      pr: prompt.maxes.pr,
                    );
                    if (entered != null && context.mounted) {
                      Navigator.pop(context, RunMaxEntered(weightKg: entered.weightKg, reps: entered.reps));
                    }
                  },
                  child: const Text('Enter my own'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  key: const Key('run_max_prompt_keep'),
                  style: secondary,
                  onPressed: () => Navigator.pop(context, const RunMaxKeep()),
                  child: Text('Keep ${suggestionNumber(s.currentKg, unit)}'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// "2 of 3 at 252 lbs · RPE 10" for the set that shows how the session went.
String _sessionLine(RunSession session, String unit) {
  final WorkoutSet? set = session.telling;
  if (set == null || set.actualWeightKg == null || set.actualReps == null) {
    return switch (session.feel) {
      SessionFeel.hard => 'Hard',
      SessionFeel.easy => 'Easy',
      SessionFeel.normal => 'As prescribed',
    };
  }
  final reps = set.targetReps != null && set.actualReps! < set.targetReps! ? '${set.actualReps} of ${set.targetReps}' : '${set.actualReps}';
  final rpe = set.actualRpe == null ? '' : ' · RPE ${set.actualRpe! == set.actualRpe!.roundToDouble() ? set.actualRpe!.round() : set.actualRpe}';
  final target = set.rpeMax ?? set.rpeMin;
  final against = session.feel == SessionFeel.easy && target != null ? ' (target ${target == target.roundToDouble() ? target.round() : target})' : '';
  return '$reps at ${formatWeightForPreference(set.actualWeightKg!, unit)}$rpe$against';
}
