import 'package:material_ui/material_ui.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/utils/weight_converter.dart';
import '../../../core/utils/one_rep_max_formula.dart';
import '../../../shared/widgets/list_group.dart';
import '../utils/current_max.dart';

/// One lift on the Maxes view (#231): the **current max** large, with what
/// it's from, then the **Best** small beneath it when the lifter has been
/// stronger. A current max older than [kCurrentMaxStaleAfter] asks "Still
/// right?" with Yes ([onKeep]) and Update ([onUpdate]).
///
/// The buttons sit in their own row beside the tappable tile, never inside
/// it, so each is its own control for screen readers.
class MaxCard extends StatelessWidget {
  const MaxCard({
    super.key,
    required this.exerciseName,
    required this.maxes,
    required this.formula,
    required this.unit,
    required this.now,
    required this.showAlsoBest,
    this.onTap,
    this.onKeep,
    this.onUpdate,
  });

  final String exerciseName;
  final LiftMaxes maxes;
  final OneRepMaxFormula formula;
  final String unit;
  final DateTime now;

  /// Says "Also your best" when the current max is the best. Off for a lift
  /// with a single entry, where it would say nothing.
  final bool showAlsoBest;
  final VoidCallback? onTap;
  final VoidCallback? onKeep;
  final VoidCallback? onUpdate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    final palette = tokens.palette;
    final entry = maxes.entry;
    final stale = isCurrentMaxStale(entry.date, now);
    final source = entry.reps == 1
        ? 'Current max · as of ${formatDate(entry.date)}'
        : 'From ${formatWeightForPreference(entry.weightKg, unit)} × ${entry.reps} · ${formatDate(entry.date)}';
    final best = maxes.best;
    final bestKg = best == null
        ? null
        : (best.reps == 1
            ? best.weightKg
            : estimateOneRepMaxKg(weightKg: best.weightKg, reps: best.reps, formula: formula));

    final small = theme.textTheme.bodySmall?.copyWith(color: palette.fg3);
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
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.end,
                alignment: WrapAlignment.spaceBetween,
                spacing: 12,
                runSpacing: 2,
                children: [
                  Text(
                    formatResolvedWeight(maxes.max.kg, unit, estimated: maxes.max.isEstimated),
                    key: const Key('max_card_current'),
                    style: tokens.weightLg.copyWith(color: palette.fg1),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Text(source, key: const Key('max_card_source'), style: small),
                  ),
                ],
              ),
              if (bestKg != null) ...[
                const SizedBox(height: 10),
                Divider(height: 1, color: palette.borderSubtle),
                const SizedBox(height: 10),
                Text.rich(
                  key: const Key('max_card_best'),
                  TextSpan(
                    style: theme.textTheme.bodySmall?.copyWith(color: palette.fg2),
                    children: [
                      const TextSpan(text: 'Best '),
                      TextSpan(
                        text: formatResolvedWeight(bestKg, unit, estimated: best!.reps > 1),
                        style: tokens.weightSm.copyWith(color: palette.fg1),
                      ),
                      TextSpan(text: ' · ${formatDate(best.date)}'),
                    ],
                  ),
                ),
              ] else if (showAlsoBest) ...[
                const SizedBox(height: 10),
                Divider(height: 1, color: palette.borderSubtle),
                const SizedBox(height: 10),
                Text(
                  'Also your best',
                  key: const Key('max_card_also_best'),
                  style: theme.textTheme.bodySmall?.copyWith(color: palette.primaryText),
                ),
              ],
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
                      'Set ${timeAgoLabel(entry.date, now)}. Still right?',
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
