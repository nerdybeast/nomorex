import 'package:material_ui/material_ui.dart';
import '../../core/theme/app_theme.dart';
import 'responsive_layout.dart';

/// "What is RPE?" (#233): what the numbers mean, counted by reps left, why
/// logging it is worth a tap, and what a target like "3 × 5 · RPE 8" asks
/// for. One sheet for every place that explains RPE: the Log set sheet's
/// info icon and the live workout's "What do RPE numbers mean?" link. A
/// bottom sheet on a phone, a centered panel wider.
Future<void> showRpeInfoSheet(BuildContext context) {
  const body = RpeInfoBody();
  if (isMobile(context)) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => body,
    );
  }
  return showDialog<void>(
    context: context,
    builder: (_) => Dialog(
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480), child: body),
    ),
  );
}

class RpeInfoBody extends StatelessWidget {
  const RpeInfoBody({super.key});

  static const _scale = [
    ('RPE 10', 'None left.', "Another rep wasn't happening."),
    ('RPE 9', '1 more.', 'Hard, but you had one in you.'),
    ('RPE 8', '2 more.', 'Heavy and solid.'),
    ('RPE 7', '3 or more.', 'The bar moved well.'),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    final palette = tokens.palette;
    final body = theme.textTheme.bodyMedium?.copyWith(color: palette.fg2);
    final strong = theme.textTheme.bodyMedium?.copyWith(color: palette.fg1, fontWeight: FontWeight.w600);

    Widget heading(String text) => Padding(
          padding: const EdgeInsets.only(top: 20, bottom: 6),
          child: Semantics(header: true, child: Text(text, style: theme.textTheme.titleSmall)),
        );

    return SingleChildScrollView(
      key: const Key('rpe_info'),
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(header: true, child: Text('What is RPE?', style: theme.textTheme.titleLarge)),
          const SizedBox(height: 8),
          Text.rich(
            TextSpan(
              style: body,
              children: [
                TextSpan(text: 'Rate of perceived exertion', style: strong),
                const TextSpan(
                  text: ': how hard a set was, on a scale up to 10. In lifting, you count it by the reps '
                      'you had left when you racked the bar.',
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border.all(color: palette.borderSubtle),
              borderRadius: BorderRadius.circular(NomorexSizes.radiusMd),
            ),
            child: Column(
              children: [
                for (final (i, (rpe, left, feel)) in _scale.indexed) ...[
                  if (i > 0) Divider(height: 1, color: palette.borderSubtle),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 64,
                          child: Text(rpe, style: tokens.weightSm.copyWith(color: palette.primaryText)),
                        ),
                        Expanded(
                          child: Text.rich(TextSpan(
                            style: body,
                            children: [TextSpan(text: '$left ', style: strong), TextSpan(text: feel)],
                          )),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text('The rule: 10 minus the reps you had left.', style: body),
          heading("Why it's worth a tap"),
          Text(
            'A program says what to lift. RPE says how it went. Two lifters can both finish the same sets, '
            'one at RPE 7 and one at RPE 10, and they need different weights next week.',
            style: body,
          ),
          const SizedBox(height: 8),
          Text(
            'NoMoreX uses it to check that your current max still fits. Sets at 85% should feel about '
            "RPE 8. If they keep landing at 10, your max is probably set too high, and we'll suggest a "
            'new one. You decide whether to use it.',
            style: body,
          ),
          heading('On a program'),
          Text.rich(TextSpan(
            style: body,
            children: [
              const TextSpan(text: 'Some sets carry a target, like '),
              TextSpan(text: '3 × 5 · RPE 8', style: tokens.weightSm.copyWith(color: palette.fg1)),
              const TextSpan(
                text: ': pick a weight you can do for 5 with about 2 left. Your coach can read what you '
                    'logged against it.',
              ),
            ],
          )),
          const SizedBox(height: 20),
          FilledButton(
            key: const Key('rpe_info_done'),
            onPressed: () => Navigator.pop(context),
            child: const Text('Got it'),
          ),
        ],
      ),
    );
  }
}
