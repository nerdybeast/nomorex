import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/utils/weight_converter.dart';
import '../../../shared/widgets/list_group.dart';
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

/// PR history's current max (#249), in a section of its own: the number the
/// lifter's percentages come from, where it's from, and a quiet Update. Never
/// part of the history below it.
///
/// A slim row above the PR on a phone; [stacked] beside it on a wide window,
/// where there's room to say what it's for.
class CurrentMaxCard extends StatelessWidget {
  const CurrentMaxCard({
    super.key,
    required this.maxes,
    required this.unit,
    required this.onUpdate,
    this.stacked = false,
  });

  /// Null when nothing sets a current max yet.
  final LiftMaxes? maxes;
  final String unit;
  final VoidCallback onUpdate;
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    final palette = tokens.palette;
    final maxes = this.maxes;
    final small = theme.textTheme.bodySmall?.copyWith(color: palette.fg3);
    final source = maxes == null ? null : currentMaxSource(maxes, unit);

    final facts = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Current max', style: tokens.bodySmall),
        const SizedBox(height: 2),
        Text(
          maxes == null
              ? 'Not set yet'
              : formatResolvedWeight(maxes.max.kg, unit, estimated: maxes.max.isEstimated),
          key: const Key('current_max_value'),
          style: (stacked ? tokens.weightLg : tokens.weightMd).copyWith(color: palette.fg1),
        ),
        const SizedBox(height: 2),
        Text(
          source == null
              ? 'Percentage sets need one to work out their loads.'
              : stacked
                  ? '$source. Percentage sets in your workouts and programs are worked out from this.'
                  : maxes!.max.isEstimated
                      ? source
                      : '$source · sets your percentages',
          key: const Key('current_max_source'),
          style: small,
        ),
      ],
    );
    final label = maxes == null ? 'Set' : 'Update';
    final button = FilledButton(
      key: const Key('pr_history_update_max'),
      style: stacked
          ? tokens.secondaryButtonStyle
          : tokens.secondaryButtonStyle.copyWith(minimumSize: const WidgetStatePropertyAll(Size(64, 44))),
      onPressed: onUpdate,
      // The full name either way, so a screen reader hears what it updates.
      child: Text(stacked ? '$label current max' : label, semanticsLabel: '$label current max'),
    );

    return ListGroup(
      children: [
        Padding(
          key: const Key('current_max_card'),
          padding: const EdgeInsets.all(16),
          child: stacked
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [facts, const SizedBox(height: 16), button],
                )
              : Row(children: [Expanded(child: facts), const SizedBox(width: 12), button]),
        ),
      ],
    );
  }
}
