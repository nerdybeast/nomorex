import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/utils/one_rep_max_formula.dart';
import '../../../core/utils/weight_converter.dart';
import '../../../shared/models/one_rep_max.dart';
import '../../../shared/widgets/list_group.dart';
import '../utils/finish_milestones.dart';
import '../utils/lift_labels.dart';
import '../utils/pr_records.dart';
import '../utils/progression_points.dart';
import 'max_suggestion_card.dart';
import 'pr_progression.dart';
import 'update_max_sheet.dart';

/// "328 lbs (est.)": a max short enough for a button.
String _maxLabel(OneRepMax max, String unit) =>
    '${formatShortWeight(max.kg, unit)}${max.isEstimated ? ' (est.)' : ''}';

/// The Finish screen's achievements (#249), one per lift: a new all-time PR
/// in orange, a best set or a set over the current max in blue, "Did you get
/// 315 lbs × 2?" for a PR in a set nobody logged, and first PRs as a quiet
/// list. Answers are only collected here; the screen saves them after the
/// workout.
class FinishMilestones extends StatelessWidget {
  const FinishMilestones({
    super.key,
    required this.milestones,
    required this.answers,
    required this.declined,
    required this.formula,
    required this.unit,
    required this.onAnswer,
    required this.onGotIt,
    required this.onDecline,
  });

  final List<FinishMilestone> milestones;

  /// By [FinishMilestone.key].
  final Map<String, MilestoneAnswer> answers;

  /// Sets the lifter said they didn't get, by set id, with each one's name
  /// ("set 3").
  final Map<String, String> declined;
  final OneRepMaxFormula formula;
  final String unit;

  /// Null undoes the answer.
  final void Function(FinishMilestone milestone, MilestoneAnswer? answer) onAnswer;

  /// Logs the set as prescribed; null while busy.
  final ValueChanged<FinishMilestone>? onGotIt;
  final void Function(String setId, {required bool declined}) onDecline;

  @override
  Widget build(BuildContext context) {
    final firsts = milestones.where((m) => m.kind == MilestoneKind.firstPr).toList();
    final cards = <Widget>[
      for (final m in milestones)
        if (m.kind == MilestoneKind.askPr)
          _AskCard(
            key: ValueKey('milestone_ask_${m.exerciseId}'),
            milestone: m,
            unit: unit,
            onYes: onGotIt == null ? null : () => onGotIt!(m),
            onNo: () => onDecline(m.setId, declined: true),
          )
        else if (m.kind != MilestoneKind.firstPr)
          MilestoneCard(
            key: ValueKey('milestone_${m.exerciseId}'),
            milestone: m,
            answer: answers[m.key],
            formula: formula,
            unit: unit,
            onAnswer: (a) => onAnswer(m, a),
          ),
      for (final MapEntry(key: setId, value: label) in declined.entries)
        MaxSuggestionAnswered(
          key: ValueKey('milestone_declined_$setId'),
          text: 'Not counted as a PR. Tap $label to log what you did.',
          onUndo: () => onDecline(setId, declined: false),
        ),
      if (firsts.isNotEmpty) _FirstPrs(milestones: firsts, answers: answers, unit: unit, onAnswer: onAnswer),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final card in cards) Padding(padding: const EdgeInsets.only(top: 12), child: card),
      ],
    );
  }
}

/// A new all-time PR (orange, trophy), or a best that isn't one (blue,
/// medal): the only place blue is used for more than text.
class MilestoneCard extends StatelessWidget {
  const MilestoneCard({
    super.key,
    required this.milestone,
    required this.answer,
    required this.formula,
    required this.unit,
    required this.onAnswer,
  });

  final FinishMilestone milestone;
  final MilestoneAnswer? answer;
  final OneRepMaxFormula formula;
  final String unit;
  final ValueChanged<MilestoneAnswer?> onAnswer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    final p = tokens.palette;
    final m = milestone;
    final isPr = m.kind == MilestoneKind.pr;
    final accent = isPr ? p.primaryText : p.info;
    final small = theme.textTheme.bodySmall?.copyWith(color: p.fg2);

    final heading = isPr
        ? 'New all-time PR'
        : m.bestOfReps != null
            ? 'Your best set of ${m.bestOfReps} yet'
            : 'Over your current max';

    // Only a climb is drawn: the same weight for more reps has none.
    final before = isPr
        ? [for (final s in prSteps(m.entries)) s.kg]
        : [for (final s in currentMaxSteps(m.entries, formula)) s.kg];
    final to = isPr ? m.weightKg : m.newMax?.kg;
    final climbs = to != null && before.isNotEmpty && to - before.last >= kSameLiftToleranceKg;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.bg1,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: isPr ? p.primaryBorder : p.info),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: isPr ? p.primarySubtle : p.infoSubtle,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(9)),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  Icon(isPr ? Icons.emoji_events_outlined : Icons.military_tech_outlined, size: 22, color: accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(heading, style: theme.textTheme.titleMedium?.copyWith(color: accent)),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(m.exerciseName, style: theme.textTheme.titleSmall),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    formatWeightForPreference(m.weightKg, unit),
                    style: tokens.weightLg.copyWith(fontSize: 24, height: 32 / 24, color: p.fg1),
                  ),
                ),
                const SizedBox(height: 2),
                Text(_detail(), key: const Key('milestone_detail'), style: small),
                if (climbs) ...[
                  const SizedBox(height: 12),
                  ExcludeSemantics(
                    child: SizedBox(
                      height: 72,
                      child: CustomPaint(
                        painter: _ClimbPainter(
                          before: before.length > 4 ? before.sublist(before.length - 4) : before,
                          to: to,
                          color: accent,
                          past: p.borderControl,
                          dashed: !isPr,
                          fromLabel: isPr ? null : formatShortWeight(before.last, unit),
                          toLabel: isPr ? null : _maxLabel(m.newMax!, unit),
                          labelStyle: tokens.weightXs,
                          labelColor: p.fg2,
                        ),
                      ),
                    ),
                  ),
                ],
                if (m.asksForMax) ...[
                  const SizedBox(height: 14),
                  Divider(height: 1, color: p.borderSubtle),
                  const SizedBox(height: 14),
                  if (answer == null) _question(context) else _answered(context, answer!),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _detail() {
    final m = milestone;
    final reps = repsLabel(m.reps);
    if (m.kind == MilestoneKind.pr) {
      final pr = m.pr!;
      final gain = m.weightKg - pr.weightKg;
      if (gain.abs() < kSameLiftToleranceKg) {
        final more = m.reps - pr.reps;
        return '$reps · ${more == 1 ? 'one more rep' : '$more more reps'} than your best';
      }
      return '$reps · ${formatShortWeight(gain, unit)} over your PR from ${formatDate(pr.date)}';
    }
    final max = m.newMax;
    if (max == null) return '$reps · your heaviest yet for ${m.reps} or more';
    return max.isEstimated
        ? '$reps · points to a max of about ${formatShortWeight(max.kg, unit)}'
        : '$reps · ${formatShortWeight(max.kg - m.current!.kg, unit)} over your current max';
  }

  Widget _question(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    final m = milestone;
    final isPr = m.kind == MilestoneKind.pr;
    final max = m.newMax!;
    final style = tokens.secondaryButtonStyle.copyWith(
      minimumSize: const WidgetStatePropertyAll(Size(64, 44)),
      padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 10)),
    );
    final use = FilledButton(
      key: const Key('milestone_use'),
      style: style,
      onPressed: () => onAnswer(const MilestoneUse()),
      child: Text('Use ${_maxLabel(max, unit)}', textAlign: TextAlign.center),
    );
    final keep = FilledButton(
      key: const Key('milestone_keep'),
      style: style,
      onPressed: () => onAnswer(const MilestoneKeep()),
      child: Text(
        m.current == null ? 'Not now' : 'Keep ${formatShortWeight(m.current!.kg, unit)}',
        textAlign: TextAlign.center,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          isPr ? 'Use ${_maxLabel(max, unit)} as your current max too?' : 'Update your current max?',
          style: theme.textTheme.titleSmall,
        ),
        const SizedBox(height: 2),
        Text(
          isPr
              ? 'Your next percentage sets follow it. The PR is saved either way.'
              : 'Your next percentage sets follow it. Your all-time PR stays '
                  '${formatShortWeight(m.pr!.weightKg, unit)} until you lift more.',
          style: tokens.bodySmall,
        ),
        const SizedBox(height: 12),
        if (isPr)
          Row(children: [Expanded(child: use), const SizedBox(width: 8), Expanded(child: keep)])
        else ...[
          use,
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  key: const Key('milestone_enter'),
                  style: style,
                  onPressed: () => _enterOwn(context),
                  child: const Text('Enter my own', textAlign: TextAlign.center),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(child: keep),
            ],
          ),
        ],
      ],
    );
  }

  Future<void> _enterOwn(BuildContext context) async {
    final m = milestone;
    final entered = await showMaxEntrySheet(
      context,
      title: 'Current max for ${m.exerciseName}',
      subtitle: "A weight you've lifted recently, not a guess",
      doneLabel: 'Use this max',
      initialKg: m.weightKg,
      initialReps: m.reps,
      pr: m.pr,
    );
    if (entered != null && context.mounted) onAnswer(MilestoneEntered(entered.weightKg, entered.reps));
  }

  Widget _answered(BuildContext context, MilestoneAnswer answer) {
    final m = milestone;
    final text = switch (answer) {
      MilestoneUse() => 'Current max becomes ${_maxLabel(m.newMax!, unit)} when you save.',
      MilestoneEntered(:final weightKg, :final reps) =>
        'Current max is worked out from ${liftLabel(weightKg, reps, unit)} when you save.',
      MilestoneKeep() =>
        m.current == null ? 'No current max set.' : 'Current max stays ${formatShortWeight(m.current!.kg, unit)}.',
    };
    return Row(
      key: const Key('milestone_answered'),
      children: [
        Expanded(child: Text(text, style: Theme.of(context).textTheme.bodyMedium)),
        TextButton(key: const Key('milestone_undo'), onPressed: () => onAnswer(null), child: const Text('Undo')),
      ],
    );
  }
}

/// "Did you get 315 lbs × 2?": a PR in a set nobody logged.
class _AskCard extends StatelessWidget {
  const _AskCard({super.key, required this.milestone, required this.unit, required this.onYes, required this.onNo});

  final FinishMilestone milestone;
  final String unit;
  final VoidCallback? onYes;
  final VoidCallback onNo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    final m = milestone;
    final gain = m.weightKg - m.pr!.weightKg;
    final more = m.reps - m.pr!.reps;
    final by = gain.abs() < kSameLiftToleranceKg
        ? '${more == 1 ? 'one more rep' : '$more more reps'} than your best'
        : '${formatShortWeight(gain, unit)} over your best';
    final style = tokens.secondaryButtonStyle.copyWith(minimumSize: const WidgetStatePropertyAll(Size(64, 44)));
    return ListGroup(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text('Did you get ${liftLabel(m.weightKg, m.reps, unit)}?', style: theme.textTheme.titleMedium),
              ),
              const SizedBox(height: 4),
              Text(
                "You didn't log this ${m.exerciseName} set. If you did it as written, it's a new all-time PR: $by.",
                style: theme.textTheme.bodyMedium?.copyWith(color: tokens.palette.fg2),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      key: const Key('milestone_got_it'),
                      style: style,
                      onPressed: onYes,
                      child: const Text('Yes, I got it'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                      key: const Key('milestone_missed'),
                      style: style,
                      onPressed: onNo,
                      child: const Text('No'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Lifts logged for the first time: each best set is saved as the first PR,
/// with a switch to use it as the current max. One list, because a new
/// lifter's first workout has several.
class _FirstPrs extends StatelessWidget {
  const _FirstPrs({required this.milestones, required this.answers, required this.unit, required this.onAnswer});

  final List<FinishMilestone> milestones;
  final Map<String, MilestoneAnswer> answers;
  final String unit;
  final void Function(FinishMilestone milestone, MilestoneAnswer? answer) onAnswer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    final p = tokens.palette;
    return ListGroup(
      key: const Key('finish_first_prs'),
      header: ColoredBox(
        color: p.bg0,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(milestones.length == 1 ? 'First PR' : 'First PRs', style: theme.textTheme.titleSmall),
              ),
              Text('Saved to your PR history, so you have something to beat.', style: tokens.bodySmall),
            ],
          ),
        ),
      ),
      children: [
        for (final m in milestones)
          Padding(
            key: ValueKey('first_pr_${m.exerciseId}'),
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Wrap(
                    spacing: 12,
                    alignment: WrapAlignment.spaceBetween,
                    children: [
                      Text(m.exerciseName, style: theme.textTheme.titleSmall),
                      Text(liftLabel(m.weightKg, m.reps, unit), style: tokens.weight.copyWith(color: p.fg1)),
                    ],
                  ),
                ),
                if (m.newMax case final max?)
                  SwitchListTile(
                    key: ValueKey('first_pr_max_${m.exerciseId}'),
                    dense: true,
                    contentPadding: const EdgeInsets.fromLTRB(16, 0, 12, 0),
                    title: Text(
                      'Use ${_maxLabel(max, unit)} as your current max',
                      style: theme.textTheme.bodySmall?.copyWith(color: p.fg2),
                    ),
                    value: answers[m.key] is MilestoneUse,
                    onChanged: (on) => onAnswer(m, on ? const MilestoneUse() : null),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// The steps so far in gray, then the new one in [color]. Decorative: the
/// steps are evenly spaced, not by date.
class _ClimbPainter extends CustomPainter {
  _ClimbPainter({
    required this.before,
    required this.to,
    required this.color,
    required this.past,
    required this.dashed,
    required this.fromLabel,
    required this.toLabel,
    required this.labelStyle,
    required this.labelColor,
  });

  final List<double> before;
  final double to;
  final Color color;
  final Color past;
  final bool dashed;
  final String? fromLabel;
  final String? toLabel;
  final TextStyle labelStyle;
  final Color labelColor;

  @override
  void paint(Canvas canvas, Size size) {
    final low = [...before, to].reduce((a, b) => a < b ? a : b);
    const top = 6.0;
    // Room under the last step for its label.
    final bottom = size.height - (fromLabel == null ? 4 : 20);
    final turn = size.width * 0.68;
    double y(double kg) => bottom - (kg - low) / (to - low) * (bottom - top);

    final gray = Path()..moveTo(0, y(before.first));
    for (var i = 1; i < before.length; i++) {
      final x = turn * i / before.length;
      gray
        ..lineTo(x, y(before[i - 1]))
        ..lineTo(x, y(before[i]));
    }
    gray.lineTo(turn, y(before.last));
    canvas.drawPath(dashed ? dashPath(gray) : gray, linePaint(past));

    final rise = Path()
      ..moveTo(turn, y(before.last))
      ..lineTo(turn, y(to))
      ..lineTo(size.width, y(to));
    canvas.drawPath(dashed ? dashPath(rise, dash: 6, gap: 4) : rise, linePaint(color, width: 3));
    canvas.drawCircle(Offset(turn, y(to)), 5, Paint()..color = color);

    TextPainter label(String text, Color c) => TextPainter(
          text: TextSpan(text: text, style: labelStyle.copyWith(color: c)),
          textDirection: TextDirection.ltr,
        )..layout();
    if (fromLabel != null) {
      final l = label(fromLabel!, labelColor);
      l.paint(canvas, Offset((turn - l.width).clamp(0, size.width), y(before.last) + 5));
    }
    if (toLabel != null) {
      final l = label(toLabel!, color);
      l.paint(canvas, Offset(size.width - l.width, y(to) + 7));
    }
  }

  @override
  bool shouldRepaint(_ClimbPainter old) =>
      old.to != to || old.color != color || old.past != past || old.before.length != before.length;
}
