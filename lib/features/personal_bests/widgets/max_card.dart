import 'package:material_ui/material_ui.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/utils/weight_converter.dart';
import '../../../shared/widgets/list_group.dart';
import '../models/personal_best.dart';
import '../utils/current_max.dart';
import '../utils/lift_labels.dart';

/// One lift on the Maxes view (#249): its **all-time PR** large, then the
/// **current max** small beneath it. A current max older than
/// [kCurrentMaxStaleAfter] asks "Still right?" with Yes ([onKeep]) and Update
/// ([onUpdate]).
///
/// The buttons sit in their own row beside the tappable tile, never inside
/// it, so each is its own control for screen readers.
class MaxCard extends StatelessWidget {
  const MaxCard({
    super.key,
    required this.exerciseName,
    required this.pr,
    required this.maxes,
    required this.unit,
    required this.now,
    this.onTap,
    this.onKeep,
    this.onUpdate,
  });

  final String exerciseName;

  /// The all-time PR, or null when the lift has only an estimate.
  final PersonalBest? pr;

  /// The current max, or null when nothing sets one.
  final LiftMaxes? maxes;
  final String unit;
  final DateTime now;
  final VoidCallback? onTap;
  final VoidCallback? onKeep;
  final VoidCallback? onUpdate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    final palette = tokens.palette;
    final pr = this.pr;
    final maxes = this.maxes;
    final since = maxes?.entry.currentMaxDate;
    final stale = since != null && isCurrentMaxStale(since, now);
    final small = theme.textTheme.bodySmall?.copyWith(color: palette.fg2);

    // The theme's buttons fill the width; these two sit side by side in the
    // band, so they size to their labels.
    final bandButton = tokens.secondaryButtonStyle.copyWith(
      minimumSize: const WidgetStatePropertyAll(Size(64, 40)),
      padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 14)),
    );
    return ListGroup(
      children: [
        GroupableTile(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text(exerciseName, style: theme.textTheme.titleSmall)),
                  if (onTap != null) Icon(Icons.chevron_right, size: 20, color: palette.fg3),
                ],
              ),
              const SizedBox(height: 4),
              if (pr == null)
                Text('No PR yet', key: const Key('max_card_no_pr'), style: small)
              else ...[
                Row(
                  children: [
                    Icon(
                      Icons.emoji_events_outlined,
                      size: 18,
                      color: palette.primaryText,
                      semanticLabel: 'All-time PR',
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        formatWeightForPreference(pr.weightKg, unit),
                        key: const Key('max_card_pr'),
                        style: tokens.weightLg.copyWith(color: palette.fg1),
                      ),
                    ),
                  ],
                ),
                Text('${repsLabel(pr.reps)} · ${formatDate(pr.date)}', style: small),
              ],
              const SizedBox(height: 10),
              Divider(height: 1, color: palette.borderSubtle),
              const SizedBox(height: 10),
              if (maxes == null)
                Text('No current max', key: const Key('max_card_current'), style: small)
              else if (maxes.isPr && !maxes.max.isEstimated)
                Text('Current max is the same', key: const Key('max_card_current'), style: small)
              else
                Text.rich(
                  key: const Key('max_card_current'),
                  TextSpan(
                    style: small,
                    children: [
                      const TextSpan(text: 'Current max '),
                      TextSpan(
                        text: formatResolvedWeight(maxes.max.kg, unit, estimated: maxes.max.isEstimated),
                        style: tokens.weightSm.copyWith(color: palette.fg1),
                      ),
                      TextSpan(text: ' · ${since!.year == now.year ? formatShortDate(since) : formatDate(since)}'),
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (stale)
          ColoredBox(
            key: const Key('max_card_stale'),
            color: palette.primarySubtle,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Set ${timeAgoLabel(since, now)}. Still right?',
                      style: theme.textTheme.bodySmall?.copyWith(color: palette.fg1),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    key: const Key('max_card_keep'),
                    style: bandButton,
                    onPressed: onKeep,
                    child: const Text('Yes'),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    key: const Key('max_card_update'),
                    style: bandButton,
                    onPressed: onUpdate,
                    child: const Text('Update'),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
