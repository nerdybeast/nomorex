import 'package:material_ui/material_ui.dart';
import '../../core/theme/app_theme.dart';
import 'list_group.dart';

/// Displays a single personal best entry.
/// [exerciseName], [weightDisplay] (pre-formatted, e.g. "120.0 kg"),
/// [reps], and [dateDisplay] (pre-formatted) are all passed in as strings
/// so this widget has no dependency on the data layer.
///
/// [notes] renders full-width beneath the main row when non-empty.
/// [notesMaxLines] clips it with an ellipsis (list views want 2 so rows stay
/// scannable); leave it null to show the whole note.
///
/// [estimatedOneRepMaxDisplay] (pre-formatted, e.g. "Est. 1RM 112.5 kg") is
/// the 1RM inferred from a multi-rep entry. Pass null on singles, where the
/// estimate is just the lifted weight again.
///
/// [allTimeBest] adds an "ALL-TIME BEST" pill under the date. Only PR history
/// sets it; the caller decides which entry qualifies (see `allTimeBest()`).
///
/// [kindLabel] names what the entry is under its date ("Record", "Current
/// max", "From a workout"), and [trophy] marks a real record (#231). Lift
/// history sets both; elsewhere they're left off.
///
/// [footer] renders full-width as the card's last line, below any notes.
/// My PRs uses it for the lift's progression trend.
class PrCard extends StatelessWidget {
  const PrCard({
    super.key,
    required this.exerciseName,
    required this.weightDisplay,
    required this.reps,
    required this.dateDisplay,
    this.notes,
    this.notesMaxLines,
    this.estimatedOneRepMaxDisplay,
    this.allTimeBest = false,
    this.kindLabel,
    this.trophy = false,
    this.footer,
    this.onTap,
    this.onDelete,
  });

  final String exerciseName;
  final String weightDisplay;
  final int reps;
  final String dateDisplay;
  final String? notes;
  final int? notesMaxLines;
  final String? estimatedOneRepMaxDisplay;
  final bool allTimeBest;
  final String? kindLabel;
  final bool trophy;
  final Widget? footer;
  final VoidCallback? onTap;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    final palette = tokens.palette;
    final note = notes;
    final estimate = estimatedOneRepMaxDisplay;
    return GroupableTile(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(exerciseName, style: theme.textTheme.titleSmall),
                    const SizedBox(height: 2),
                    Text(
                      dateDisplay,
                      style: theme.textTheme.bodySmall?.copyWith(color: palette.fg3),
                    ),
                    if (kindLabel != null)
                      Row(
                        children: [
                          if (trophy) ...[
                            Icon(
                              Icons.emoji_events_outlined,
                              key: const Key('pr_card_trophy'),
                              size: 14,
                              color: palette.primaryText,
                            ),
                            const SizedBox(width: 4),
                          ],
                          Flexible(
                            child: Text(
                              kindLabel!,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: trophy ? palette.primaryText : palette.fg3,
                              ),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  // Weights are always mono, so loads line up down a list.
                  Text(weightDisplay, style: tokens.weightMd.copyWith(color: palette.fg1)),
                  Text(
                    reps == 1 ? '1 rep' : '$reps reps',
                    style: theme.textTheme.bodySmall?.copyWith(color: palette.fg3),
                  ),
                ],
              ),
              if (onDelete != null) ...[
                const SizedBox(width: 4),
                IconButton(
                  icon: const Icon(Icons.delete_outline, size: 20),
                  tooltip: 'Delete',
                  onPressed: onDelete,
                ),
              ] else if (onTap != null) ...[
                const SizedBox(width: 8),
                Icon(Icons.chevron_right, size: 20, color: palette.fg3),
              ],
            ],
          ),
          // Right-aligned so it reads as part of the numbers column, but
          // laid out full-width rather than as a third line inside it —
          // the 'both' unit preference makes this string long enough
          // ("Est. 1RM 394 lbs / 179 kg") to overflow a narrow column.
          if (estimate != null) ...[
            const SizedBox(height: 2),
            Align(
              alignment: Alignment.centerRight,
              child: Text(
                estimate,
                style: tokens.weightSm.copyWith(color: palette.info),
              ),
            ),
          ],
          // Below the row and its estimate (which stays with the load), not in
          // the name column: the pill can't wrap, and on a narrow phone a long
          // name beside a "lbs / kg" load leaves that column too thin for it.
          if (allTimeBest) ...[
            const SizedBox(height: 6),
            const _AllTimeBestPill(key: Key('pr_card_all_time_best')),
          ],
          // Full-width rather than tucked into the left column, so a long
          // note wraps across the whole row and the weight/reps column
          // stays lined up with the exercise name.
          if (note != null && note.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              note,
              maxLines: notesMaxLines,
              overflow: notesMaxLines == null ? null : TextOverflow.ellipsis,
              style: tokens.bodySmall,
            ),
          ],
          if (footer != null) ...[
            const SizedBox(height: 10),
            footer!,
          ],
        ],
      ),
    );
  }
}

/// Accent-colored sibling of `ArchivedPill`: a positive marker, so it takes
/// the orange wash rather than a neutral outline.
class _AllTimeBestPill extends StatelessWidget {
  const _AllTimeBestPill({super.key});

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    final palette = tokens.palette;
    return Container(
      height: 18,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: palette.primarySubtle,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'ALL-TIME BEST',
            style: tokens.eyebrow.copyWith(height: 1, color: palette.primaryText),
          ),
        ],
      ),
    );
  }
}
