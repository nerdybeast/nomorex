import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/info_sheet.dart';

/// "Current max vs. All-time PR. What's the difference?" on PR history and
/// Training's Maxes view: the question is a link to [MaxVsPrInfoBody].
class MaxVsPrPrompt extends StatelessWidget {
  const MaxVsPrPrompt({super.key, this.alignment = WrapAlignment.center});

  /// Centered across a phone; at the start in the wide layout's column, to line
  /// up with the current max over it.
  final WrapAlignment alignment;

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    void open() => showInfoSheet(context, const MaxVsPrInfoBody());
    return Wrap(
      alignment: alignment,
      spacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text('Current max vs. All-time PR.', style: tokens.bodySmall),
        Semantics(
          button: true,
          label: "What's the difference between current max and all-time PR?",
          onTap: open,
          excludeSemantics: true,
          child: InkWell(
            key: const Key('max_vs_pr_link'),
            onTap: open,
            borderRadius: BorderRadius.circular(NomorexSizes.radiusSm),
            // Tall enough to tap comfortably, though it reads as one line.
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 13),
              child: Text(
                "What's the difference?",
                style: tokens.bodySmall.copyWith(
                  color: tokens.primaryText,
                  decoration: TextDecoration.underline,
                  decorationColor: tokens.primaryText,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// What each number is, and when to change which.
class MaxVsPrInfoBody extends StatelessWidget {
  const MaxVsPrInfoBody({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = NomorexTokens.of(context).palette;
    final body = theme.textTheme.bodyMedium?.copyWith(color: palette.fg2);
    final strong = theme.textTheme.bodyMedium?.copyWith(color: palette.fg1, fontWeight: FontWeight.w600);

    Widget number(IconData icon, Color color, String title, String what, String action, String when) => Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, size: 18, color: color),
                  const SizedBox(width: 8),
                  Expanded(child: Semantics(header: true, child: Text(title, style: theme.textTheme.titleSmall))),
                ],
              ),
              const SizedBox(height: 6),
              Text(what, style: body),
              const SizedBox(height: 8),
              Text.rich(TextSpan(
                style: body,
                children: [TextSpan(text: '$action ', style: strong), TextSpan(text: when)],
              )),
            ],
          ),
        );

    return SingleChildScrollView(
      key: const Key('max_vs_pr_info'),
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(header: true, child: Text("What's the difference?", style: theme.textTheme.titleLarge)),
          const SizedBox(height: 16),
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border.all(color: palette.borderSubtle),
              borderRadius: BorderRadius.circular(NomorexSizes.radiusMd),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                number(
                  Icons.fitness_center,
                  palette.info,
                  'Current max: what you can lift now',
                  'Percentage sets in your workouts and programs are worked out from it. It can go up or down.',
                  'Update it',
                  "when your strength has changed, like after a break or an injury, or when your sets feel "
                      'too heavy or too light.',
                ),
                Divider(height: 1, color: palette.borderSubtle),
                number(
                  Icons.emoji_events_outlined,
                  palette.primaryText,
                  "All-time PR: the most you've ever lifted",
                  "It's your record, so a lighter day never lowers it. Only weights you've actually lifted "
                      'count, never estimates.',
                  'Add a PR',
                  "when you beat your best, or to fill in a lift from before you used NoMoreX.",
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text.rich(TextSpan(
            style: body,
            children: [
              TextSpan(text: 'You rarely need to do both. ', style: strong),
              const TextSpan(
                text: 'A new all-time PR can raise your current max too, and a current max that beats your '
                    'best is saved as a PR.',
              ),
            ],
          )),
          const SizedBox(height: 20),
          FilledButton(
            key: const Key('max_vs_pr_info_done'),
            onPressed: () => Navigator.pop(context),
            child: const Text('Got it'),
          ),
        ],
      ),
    );
  }
}
