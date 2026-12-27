import 'package:material_ui/material_ui.dart';
import '../../core/theme/app_theme.dart';

/// "Are you sure" confirmation for a destructive action, matching the style
/// of FinishWorkoutScreen's "Discard workout?" dialog. Returns true only if
/// the user tapped the confirm button. [details] goes under the message.
/// With [destructive] off it's an ordinary choice, in the primary style.
Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  Widget? details,
  required String confirmLabel,
  String cancelLabel = 'Cancel',
  bool destructive = true,
}) async {
  final tokens = Theme.of(context).extension<NomorexTokens>();
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      // Buttons live in `content`, not `actions`: OverflowBar (actions'
      // layout) does a dry intrinsic-size pass that breaks the Expanded
      // pair below.
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(message),
          if (details != null) ...[const SizedBox(height: 12), details],
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  style: tokens?.secondaryButtonStyle,
                  onPressed: () => Navigator.pop(ctx, false),
                  child: Text(cancelLabel),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  style: destructive ? tokens?.dangerButtonStyle : null,
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(confirmLabel),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
  return confirmed ?? false;
}
