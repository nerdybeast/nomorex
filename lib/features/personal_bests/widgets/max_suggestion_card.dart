import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/utils/weight_converter.dart';
import '../utils/max_evidence.dart';

/// Rounds a suggested max to what the lifter would type: a whole number in
/// lbs, else the nearest 0.5 kg. So "Use 256" saves 256 lbs, not 255.8.
double roundSuggestedMaxKg(double kg, String unit) =>
    unit == 'lbs' ? lbsToKg(kgToLbs(kg).roundToDouble()) : (kg * 2).roundToDouble() / 2;

/// The number on the Use / Keep buttons: in lbs for a lbs lifter, else kg,
/// without the unit, which the sentence above already names. With both units
/// shown elsewhere, the number says it's kg.
String suggestionNumber(double kg, String unit) {
  final value = unit == 'lbs' ? kgToLbs(kg) : kg;
  final fixed = value.toStringAsFixed(1);
  final number = fixed.endsWith('.0') ? fixed.substring(0, fixed.length - 2) : fixed;
  return unit == 'both' ? '$number kg' : number;
}

/// One evidence line: "2 of 3 at 252 lbs · RPE 10 ≈ 259", with the date in
/// front when the sets weren't done today ([withDate]).
String evidenceLine(MaxEvidence e, String unit, {bool withDate = false}) {
  final reps = e.targetReps != null && e.reps < e.targetReps! ? '${e.reps} of ${e.targetReps}' : '${e.reps}';
  final rpe = e.rpe == null ? '' : ' · RPE\u00A0${e.rpe! == e.rpe!.roundToDouble() ? e.rpe!.round() : e.rpe}';
  final mark = e.isEstimate ? '≈' : '≥';
  // Non-breaking, so a wrapped line never leaves "≈" without its number.
  final estimate = suggestionNumber(roundSuggestedMaxKg(e.estimateKg, unit), unit).replaceAll(' ', '\u00A0');
  final line = '$reps at ${formatWeightForPreference(e.weightKg, unit)}$rpe\u00A0$mark\u00A0$estimate';
  return withDate ? '${formatShortDate(e.at)} · $line' : line;
}

/// What a suggestion changes, said under its question.
enum SuggestionPlace {
  /// The Finish screen and the Maxes view.
  maxes,

  /// The program-start check-in: only this program's loads matter there.
  checkIn,
}

/// A suggested current max (#234): what the logged sets say, the sets
/// themselves, then "Update your X current max?" with Use / Enter my own /
/// Keep. Used on the Finish screen, under a lift on the Maxes view and in
/// the program-start check-in.
///
/// The buttons sit in their own row, never inside a tappable tile, so each is
/// its own control for screen readers.
class MaxSuggestionCard extends StatelessWidget {
  const MaxSuggestionCard({
    super.key,
    required this.exerciseName,
    required this.suggestion,
    required this.unit,
    required this.onUse,
    required this.onEnterOwn,
    required this.onKeep,
    this.bestKg,
    this.headline,
    this.place = SuggestionPlace.maxes,
    this.datedEvidence = true,
    this.maxLines = 3,
  });

  final String exerciseName;
  final MaxSuggestion suggestion;
  final String unit;

  /// The lift's all-time best, so the card can say it stays.
  final double? bestKg;

  /// A title above the sentence, as on the Finish screen ("Back Squat was
  /// heavy today").
  final String? headline;
  final SuggestionPlace place;

  /// Dates each evidence line; off on the Finish screen, where they're today's.
  final bool datedEvidence;

  /// How many evidence lines to show; the rest are counted.
  final int maxLines;
  final VoidCallback onUse;
  final VoidCallback onEnterOwn;
  final VoidCallback onKeep;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    final palette = tokens.palette;
    final kg = roundSuggestedMaxKg(suggestion.kg, unit);
    final current = formatWeightForPreference(suggestion.currentKg, unit);
    final lines = suggestion.evidence.take(maxLines).toList();
    final more = suggestion.evidence.length - lines.length;
    final body = theme.textTheme.bodyMedium?.copyWith(color: palette.fg1);
    final small = theme.textTheme.bodySmall?.copyWith(color: palette.fg2);
    final consequence = switch (place) {
      SuggestionPlace.checkIn => "This program's ${exerciseName.toLowerCase()} loads will be figured from it.",
      SuggestionPlace.maxes => [
          'Your next percentage sets will be figured from it.',
          if (bestKg != null) 'Your best stays ${formatWeightForPreference(bestKg!, unit)}.',
        ].join(' '),
    };
    final buttonStyle = tokens.secondaryButtonStyle.copyWith(
      minimumSize: const WidgetStatePropertyAll(Size(64, 40)),
      padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 14)),
    );

    return DecoratedBox(
      key: const Key('max_suggestion'),
      decoration: BoxDecoration(
        color: palette.primarySubtle,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.borderSubtle),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (headline != null) ...[
              Text(headline!, style: theme.textTheme.titleSmall),
              const SizedBox(height: 6),
            ],
            Text.rich(
              key: const Key('max_suggestion_claim'),
              TextSpan(
                style: body,
                children: [
                  TextSpan(text: suggestion.lower ? 'Your sets point to a current max of about ' : 'Your sets show a current max of at least '),
                  TextSpan(text: formatWeightForPreference(kg, unit), style: tokens.weightSm.copyWith(color: palette.fg1)),
                  TextSpan(text: ', not $current.'),
                ],
              ),
            ),
            const SizedBox(height: 8),
            for (final e in lines)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(evidenceLine(e, unit, withDate: datedEvidence), style: tokens.weightSm.copyWith(color: palette.fg2)),
              ),
            if (more > 0)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text('and $more more ${more == 1 ? 'set' : 'sets'}', style: small),
              ),
            const SizedBox(height: 12),
            Text('Update your $exerciseName current max?', style: theme.textTheme.titleSmall),
            const SizedBox(height: 2),
            Text(consequence, style: small),
            const SizedBox(height: 12),
            // Use is the one to take, so it gets the width; the other two
            // share the row beneath it.
            FilledButton(
              key: const Key('max_suggestion_use'),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(44)),
              onPressed: onUse,
              child: Text('Use ${suggestionNumber(kg, unit)}'),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: const Key('max_suggestion_enter'),
                    style: buttonStyle,
                    onPressed: onEnterOwn,
                    child: const Text('Enter my own'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    key: const Key('max_suggestion_keep'),
                    style: buttonStyle,
                    onPressed: onKeep,
                    child: Text('Keep ${suggestionNumber(suggestion.currentKg, unit)}'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// What the card says once answered, with Undo: "Current max set to 256
/// lbs." or "Keeping 315 lbs. We'll ask again if more sets point lower."
class MaxSuggestionAnswered extends StatelessWidget {
  const MaxSuggestionAnswered({super.key, required this.text, required this.onUndo});

  final String text;
  final VoidCallback? onUndo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = NomorexTokens.of(context).palette;
    return DecoratedBox(
      key: const Key('max_suggestion_answered'),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.borderSubtle),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
        child: Row(
          children: [
            Expanded(child: Text(text, style: theme.textTheme.bodySmall?.copyWith(color: palette.fg1))),
            if (onUndo != null)
              TextButton(key: const Key('max_suggestion_undo'), onPressed: onUndo, child: const Text('Undo')),
          ],
        ),
      ),
    );
  }
}
