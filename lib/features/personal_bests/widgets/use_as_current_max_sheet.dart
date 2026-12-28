import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/utils/weight_converter.dart';
import '../../../shared/models/one_rep_max.dart';
import '../../../shared/widgets/responsive_layout.dart';
import '../models/personal_best.dart';
import '../utils/current_max.dart';
import '../utils/lift_labels.dart';

/// The percentage the sheet compares, as a program would prescribe it.
const double _kPreviewPercent = 80;

/// After a new all-time PR is saved for a lifter who set their current max
/// themselves (#249): asks whether to use the PR as the current max too, with
/// what that does to a set at 80%. The PR is saved either way, so closing it
/// keeps the current max. A bottom sheet on a phone, a dialog wider.
Future<bool> showUseAsCurrentMaxSheet(
  BuildContext context, {
  required double weightKg,
  required int reps,
  required DateTime date,
  required OneRepMax max,
  required LiftMaxes current,
  required String unit,
}) async {
  final body = _Body(weightKg: weightKg, reps: reps, date: date, max: max, current: current, unit: unit);
  final use = isMobile(context)
      ? await showModalBottomSheet<bool>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          showDragHandle: true,
          builder: (_) => body,
        )
      : await showDialog<bool>(
          context: context,
          builder: (_) => Dialog(
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: body),
          ),
        );
  return use ?? false;
}

class _Body extends StatelessWidget {
  const _Body({
    required this.weightKg,
    required this.reps,
    required this.date,
    required this.max,
    required this.current,
    required this.unit,
  });

  final double weightKg;
  final int reps;
  final DateTime date;
  final OneRepMax max;
  final LiftMaxes current;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    final palette = tokens.palette;
    final now = formatShortWeight(current.max.kg, unit);
    final next = formatShortWeight(max.kg, unit);
    final entry = current.entry;
    final how = switch (entry.kind) {
      MaxKind.current => 'You set your current max to $now on ${formatDate(entry.currentMaxDate)}.',
      MaxKind.fromWorkout => 'Your current max is $now, from your workouts.',
      MaxKind.record => 'Your current max is $now.',
    };

    Widget load(String label, OneRepMax from) => Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(
            children: [
              Expanded(child: Text(label, style: tokens.bodySmall)),
              Text(
                formatResolvedWeight(from.kg * _kPreviewPercent / 100, unit, estimated: from.isEstimated),
                style: tokens.weightSm.copyWith(color: palette.info),
              ),
            ],
          ),
        );

    return SingleChildScrollView(
      key: const Key('use_as_current_max'),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Icons.emoji_events_outlined, size: 20, color: palette.primaryText),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'All-time PR saved',
                  style: theme.textTheme.titleSmall?.copyWith(color: palette.primaryText),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(formatWeightForPreference(weightKg, unit), style: tokens.weightLg.copyWith(color: palette.fg1)),
          Text('${repsLabel(reps)} · ${formatDate(date)}', style: tokens.bodySmall),
          const SizedBox(height: 20),
          Text('Use it as your current max too?', style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text('$how Changing it changes the loads in your programs.', style: tokens.bodySmall),
          const SizedBox(height: 10),
          load('A set at ${_kPreviewPercent.round()}% now', current.max),
          load('With $next', max),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  key: const Key('use_as_current_max_keep'),
                  style: tokens.secondaryButtonStyle,
                  onPressed: () => Navigator.pop(context, false),
                  child: Text('Keep $now'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  key: const Key('use_as_current_max_use'),
                  onPressed: () => Navigator.pop(context, true),
                  child: Text('Use $next'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
