import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/utils/weight_converter.dart';
import '../models/personal_best.dart';
import '../utils/current_max.dart';
import '../utils/lift_labels.dart';

/// Where a current max comes from: "Same as your PR", "Estimated from
/// 310 lbs × 3 · Dec 26, 2026" or "Set Dec 12, 2026".
String currentMaxSource(LiftMaxes maxes, String unit) {
  final entry = maxes.entry;
  if (maxes.isPr && entry.reps == 1) return 'Same as your PR';
  final on = formatDate(entry.currentMaxDate);
  if (maxes.isPr) return 'Estimated from your PR';
  if (entry.reps > 1) return 'Estimated from ${liftLabel(entry.weightKg, entry.reps, unit)} · $on';
  return entry.kind == MaxKind.fromWorkout ? 'Estimated from your workouts · $on' : 'Set $on';
}

/// PR history's current max (#249): the number the lifter's percentages come
/// from, and where it's from. Plain text with a pencil rather than a card with
/// a button, so it reads as a fact they can edit, not something to do, and Add
/// PR stays the screen's one call to action. Never part of the history.
class CurrentMaxSection extends StatelessWidget {
  const CurrentMaxSection({super.key, required this.maxes, required this.unit, required this.onUpdate});

  /// Null when nothing sets a current max yet. Only then is there a button,
  /// because then there is something to do.
  final LiftMaxes? maxes;
  final String unit;
  final VoidCallback onUpdate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    final palette = tokens.palette;
    final maxes = this.maxes;
    final number = tokens.weightMd.copyWith(color: palette.fg1);
    final small = theme.textTheme.bodySmall?.copyWith(color: palette.fg3);

    if (maxes == null) {
      return Row(
        key: const Key('current_max'),
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Current max', style: tokens.bodySmall),
                const SizedBox(height: 2),
                Text('Not set yet', style: number),
                const SizedBox(height: 2),
                Text('Percentage sets need one to work out their loads.', style: small),
              ],
            ),
          ),
          const SizedBox(width: 12),
          FilledButton(
            key: const Key('pr_history_update_max'),
            style: tokens.secondaryButtonStyle.copyWith(minimumSize: const WidgetStatePropertyAll(Size(64, 44))),
            onPressed: onUpdate,
            child: const Text('Set', semanticsLabel: 'Set current max'),
          ),
        ],
      );
    }

    // The three lines are one tap target: the pencil alone, level with the
    // number, would be too small to hit.
    return Align(
      key: const Key('current_max'),
      alignment: Alignment.centerLeft,
      child: MergeSemantics(
        child: Semantics(
          button: true,
          child: InkWell(
            key: const Key('pr_history_update_max'),
            onTap: onUpdate,
            borderRadius: BorderRadius.circular(NomorexSizes.radiusSm),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Current max', style: tokens.bodySmall),
                  const SizedBox(height: 2),
                  // Scales down rather than breaking an estimate in two.
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          formatResolvedWeight(maxes.max.kg, unit, estimated: maxes.max.isEstimated),
                          key: const Key('current_max_value'),
                          style: number,
                        ),
                        const SizedBox(width: 8),
                        Icon(Icons.edit_outlined, size: 18, color: palette.fg2, semanticLabel: 'Update current max'),
                      ],
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(currentMaxSource(maxes, unit), key: const Key('current_max_source'), style: small),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
