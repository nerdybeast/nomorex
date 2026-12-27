import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/utils/weight_converter.dart';
import '../../personal_bests/providers/personal_bests_provider.dart';
import '../../profile/providers/profile_provider.dart';
import '../../workouts/providers/finished_workouts_provider.dart';
import '../utils/run_max_prompt.dart';

/// The run screen's note for each current max this run's sets changed
/// (#235): "Back Squat max lowered to 255 lbs · On Dec 6. Was 315 lbs.
/// Sessions from now on use it." with Undo. Shows nothing until both the
/// history and the maxes load, or when nothing changed.
class RunMaxChangeNotes extends ConsumerWidget {
  const RunMaxChangeNotes({super.key, required this.instanceId});

  final String instanceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finished = ref.watch(finishedWorkoutsProvider).asData?.value;
    final entries = ref.watch(personalBestsProvider).asData?.value;
    if (finished == null || entries == null) return const SizedBox.shrink();
    final changes = runMaxChanges(
      runId: instanceId,
      finished: finished,
      entries: entries,
      formula: ref.watch(oneRepMaxFormulaProvider),
    );
    if (changes.isEmpty) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    final palette = tokens.palette;
    final unit = ref.watch(unitPreferenceProvider);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final change in changes)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: DecoratedBox(
                key: ValueKey('run_max_change_${change.entry.exerciseId}'),
                decoration: BoxDecoration(
                  color: palette.primarySubtle,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: palette.borderSubtle),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${change.entry.exerciseName} max '
                              '${change.wasKg == null ? 'set' : change.lowered ? 'lowered' : 'raised'} to '
                              '${formatWeightForPreference(change.kg, unit)}',
                              style: theme.textTheme.titleSmall,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              [
                                'On ${formatShortDate(change.entry.currentMaxDate)}.',
                                if (change.wasKg != null) 'Was ${formatWeightForPreference(change.wasKg!, unit)}.',
                                'Sessions from now on use it.',
                              ].join(' '),
                              style: theme.textTheme.bodySmall?.copyWith(color: palette.fg2),
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        key: ValueKey('run_max_change_undo_${change.entry.exerciseId}'),
                        onPressed: () => _undo(context, ref, change),
                        child: const Text('Undo'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _undo(BuildContext context, WidgetRef ref, RunMaxChange change) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(personalBestsProvider.notifier).undoCurrentMax(change.entry);
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text("Couldn't undo. Check your connection and try again.")));
    }
  }
}
