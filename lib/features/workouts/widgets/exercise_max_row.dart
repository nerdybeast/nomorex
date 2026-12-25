import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/utils/weight_converter.dart';
import '../utils/focus_sequence.dart';
import '../utils/one_rep_max_change.dart';

/// "Your 1RM … 154 lbs / 70 kg": the max an exercise's percentages come
/// from, as its own row so it doesn't read as part of the description. The
/// weight is `fg-1`, not blue: blue is the load to lift. With a [change], a
/// second line under the label says how it moved since the workout was last
/// finished.
///
/// Content only: it sits as a row in an exercise's `ListGroup`, or in its own
/// bordered box in focus mode. The weight drops under the label when both
/// don't fit on one line.
class ExerciseMaxRow extends StatelessWidget {
  const ExerciseMaxRow({super.key, required this.oneRepMax, required this.unit, this.change});

  final ExerciseOneRepMax oneRepMax;
  final String unit;
  final OneRepMaxChange? change;

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    return MergeSemantics(
      child: Container(
        width: double.infinity,
        constraints: const BoxConstraints(minHeight: NomorexSizes.touchTarget),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        alignment: Alignment.centerLeft,
        child: SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 2,
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    oneRepMax.label,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(color: tokens.fg2),
                  ),
                  if (change case final change?) _ChangeLine(change: change, unit: unit),
                ],
              ),
              Text(
                formatResolvedWeight(oneRepMax.max.kg, unit, estimated: oneRepMax.max.isEstimated),
                key: const Key('exercise_one_rep_max_weight'),
                style: tokens.weightMd.copyWith(color: tokens.palette.fg1),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "+10 kg since Dec 2": today's 1RM against what it was the last time this
/// workout was finished. A gain in the accent, a drop muted (a lower 1RM
/// isn't a failure), no change said plainly.
class _ChangeLine extends StatelessWidget {
  const _ChangeLine({required this.change, required this.unit});

  final OneRepMaxChange change;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final p = NomorexTokens.of(context).palette;
    final base = Theme.of(context).textTheme.bodySmall!.copyWith(color: p.fg2);
    final since = change.since.toLocal();
    final day = since.year == DateTime.now().year ? DateFormat.MMMd().format(since) : formatDate(since);
    return Text.rich(
      key: const Key('exercise_one_rep_max_change'),
      TextSpan(
        style: base,
        children: change.isSame
            ? [TextSpan(text: 'Same as $day')]
            : [
                TextSpan(
                  text: formatWeightChangeForPreference(change.deltaKg, unit),
                  style: change.deltaKg > 0
                      ? base.copyWith(color: p.primaryText, fontWeight: FontWeight.w600)
                      : base.copyWith(color: p.fg3),
                ),
                TextSpan(text: ' since $day'),
              ],
      ),
    );
  }
}
