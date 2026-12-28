import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/utils/weight_converter.dart';
import '../../../shared/models/one_rep_max.dart';
import '../utils/one_rep_max_change.dart';
import '../utils/session_maxes.dart';

String _weight(OneRepMax max, String unit) => formatResolvedWeight(max.kg, unit, estimated: max.isEstimated);

/// "285 → 290 lbs / 129.3 → 131.5 kg", with the unit said once a side.
String maxChangeLabel(OneRepMax first, OneRepMax last, String unit) {
  final est = last.isEstimated ? ' (est.)' : '';
  String bare(double kg, String u) => formatWeight(kg, u).split(' ').first;
  String side(String u) => '${bare(first.kg, u)} → ${formatWeight(last.kg, u)}';
  if (unit != 'both') return '${side(unit)}$est';
  // Whole pounds, as every other 'both' weight reads.
  return '${kgToLbs(first.kg).round()} → ${formatShortWeight(last.kg, 'both')} / ${side('kg')}$est';
}

/// A workout history tile's "Current max then" (#249): what each lift's
/// percentage sets were worked out from in that session.
class SessionMaxList extends StatelessWidget {
  const SessionMaxList({super.key, required this.maxes, required this.unit});

  final List<SessionMax> maxes;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    final p = tokens.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Current max then', style: tokens.bodySmall),
        for (final m in maxes)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              children: [
                Text(m.exerciseName, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: p.fg1)),
                Text(_weight(m.max, unit), style: tokens.weightSm.copyWith(color: p.fg1)),
              ],
            ),
          ),
      ],
    );
  }
}

/// The same under an exercise's name in a finished session. A lift worked out
/// from another one's max names it.
class ExerciseSessionMax extends StatelessWidget {
  const ExerciseSessionMax({super.key, required this.max, required this.exerciseId, required this.unit});

  final SessionMax max;
  final String exerciseId;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    final other = max.exerciseId != exerciseId;
    return Text.rich(
      TextSpan(
        style: tokens.bodySmall,
        children: [
          TextSpan(text: other ? '${max.exerciseName} current max then ' : 'Current max then '),
          TextSpan(text: _weight(max.max, unit), style: tokens.weightSm.copyWith(color: tokens.palette.fg1)),
        ],
      ),
    );
  }
}

/// A program history card's "Current max during this run": each lift's max,
/// from what it started on to what it ended on.
class RunMaxList extends StatelessWidget {
  const RunMaxList({super.key, required this.maxes, required this.unit});

  final List<RunMax> maxes;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    final p = tokens.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Current max during this run', style: tokens.bodySmall),
        for (final (i, m) in maxes.indexed) ...[
          if (i > 0) Divider(height: 1, color: p.borderSubtle),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(m.exerciseName, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: p.fg1)),
                    ),
                    if (m.changedOn case final on?)
                      Text('Changed ${formatShortDate(on)}', style: tokens.bodySmall.copyWith(color: p.fg3)),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  // Changed and back again reads as the one number.
                  (m.last.kg - m.first.kg).abs() < kSameOneRepMaxToleranceKg
                      ? _weight(m.last, unit)
                      : maxChangeLabel(m.first, m.last, unit),
                  style: tokens.weightSm.copyWith(color: p.fg1),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
