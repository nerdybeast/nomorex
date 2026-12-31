import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/rpe.dart';
import '../../../shared/widgets/rpe_info_sheet.dart';

/// "How many more could you have done?" (#233): None · 1 · 2 · 3+, optional,
/// with an info icon that opens [showRpeInfoSheet]. The question is in plain
/// words; the line beneath names the RPE each answer stands for, so lifters
/// learn the scale. [missed] says the None shown came from logging fewer
/// reps than prescribed rather than from the lifter.
class EffortQuestion extends StatelessWidget {
  const EffortQuestion({
    super.key,
    required this.repsLeft,
    this.missed = false,
    required this.onChanged,
    this.question = 'How many more could you have done?',
    this.hint = "Optional. Leave it blank if you'd rather not say.",
    this.keyPrefix = 'log_set',
  });

  final String question;

  /// The line beneath until it's answered.
  final String hint;
  final String keyPrefix;

  final int? repsLeft;
  final bool missed;

  /// The reps left chosen, or null when cleared.
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    final palette = tokens.palette;
    final theme = Theme.of(context);
    final left = repsLeft;
    final line = left == null
        ? hint
        : missed && left == 0
            ? 'You got fewer reps than prescribed, so this starts at None · RPE 10'
            : repsLeftLine(left);
    return Column(
      key: Key('${keyPrefix}_effort'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Flexible(child: Text(question, style: theme.textTheme.titleSmall)),
            IconButton(
              key: Key('${keyPrefix}_rpe_info'),
              tooltip: 'What is RPE?',
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.info_outline, size: 18, color: palette.fg2),
              onPressed: () => showRpeInfoSheet(context),
            ),
          ],
        ),
        const SizedBox(height: 4),
        SegmentedButton<int>(
          key: Key('${keyPrefix}_effort_choices'),
          showSelectedIcon: false,
          emptySelectionAllowed: true,
          segments: [
            for (final n in kRepsLeftChoices)
              ButtonSegment(
                value: n,
                label: Text(repsLeftChoiceLabel(n), key: Key('${keyPrefix}_effort_$n')),
                tooltip: repsLeftLine(n),
              ),
          ],
          selected: left == null ? const <int>{} : {left},
          // Tapping the chosen answer again keeps it; Clear removes it.
          onSelectionChanged: (s) => onChanged(s.isEmpty ? left : s.single),
        ),
        const SizedBox(height: 6),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(line, key: Key('${keyPrefix}_effort_line'), style: tokens.bodySmall.copyWith(color: palette.fg2)),
              ),
            ),
            // Beside the line rather than the question, which keeps the
            // question on one line on a phone.
            if (left != null)
              TextButton(
                key: Key('${keyPrefix}_effort_clear'),
                style: TextButton.styleFrom(minimumSize: const Size(0, 32), padding: const EdgeInsets.symmetric(horizontal: 8)),
                onPressed: () => onChanged(null),
                child: const Text('Clear'),
              ),
          ],
        ),
      ],
    );
  }
}
