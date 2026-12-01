import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import 'responsive_layout.dart';

/// [style] (or the theme's filled style) sized for a page action: unchanged
/// on a phone, where filled buttons are full width; from 600px up the theme's
/// infinite minimum width is dropped and only the height kept, so the button
/// fits its label. For screens that lay out several page actions themselves
/// (Pause and Finish, Start and Save).
ButtonStyle? pageActionStyle(BuildContext context, [ButtonStyle? style]) => isMobile(context)
    ? style
    : (style ?? const ButtonStyle())
        .copyWith(minimumSize: const WidgetStatePropertyAll(Size(0, NomorexSizes.controlHeightLg)));

/// A screen's main action where it sits in the page flow (Start program,
/// View progress, Restore), with an optional one-line [hint] about what it
/// does.
///
/// On a phone it's the full-width thumb target, the hint centered under it.
/// From 600px up a full-width button would be an 840px orange slab, so it
/// sizes to its label instead, lined up with the content's left edge like the
/// title and facts above it, and the hint sits beside it.
class PageAction extends StatelessWidget {
  const PageAction({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.style,
    this.hint,
    this.trailing,
    this.busy = false,
    this.buttonKey,
    this.hintKey,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  /// A style to use instead of the primary fill, such as
  /// `NomorexTokens.secondaryButtonStyle`.
  final ButtonStyle? style;
  final String? hint;

  /// A lesser control that belongs with the action, such as a "View history"
  /// link: beside the button from 600px up, under it at the right on a phone.
  /// Used instead of [hint].
  final Widget? trailing;

  /// Shows a spinner in place of the icon while the action runs. The label
  /// stays, so the button keeps its width.
  final bool busy;
  final Key? buttonKey;
  final Key? hintKey;

  @override
  Widget build(BuildContext context) {
    final wide = !isMobile(context);
    final sized = pageActionStyle(context, style);
    final leading = busy
        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
        : icon == null
            ? null
            : Icon(icon);
    final button = leading == null
        ? FilledButton(key: buttonKey, style: sized, onPressed: onPressed, child: Text(label))
        : FilledButton.icon(
            key: buttonKey,
            style: sized,
            onPressed: busy ? null : onPressed,
            icon: leading,
            label: Text(label),
          );

    final trailing = this.trailing;
    if (trailing != null) {
      if (wide) {
        return Row(children: [button, const SizedBox(width: 8), trailing]);
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [button, Align(alignment: Alignment.centerRight, child: trailing)],
      );
    }

    final hint = this.hint;
    if (hint == null) {
      return wide ? Align(alignment: Alignment.centerLeft, child: button) : button;
    }
    final hintStyle = Theme.of(context).textTheme.bodySmall?.copyWith(color: NomorexTokens.of(context).fg3);
    if (wide) {
      return Row(
        children: [
          button,
          const SizedBox(width: 16),
          Flexible(child: Text(hint, key: hintKey, style: hintStyle)),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        button,
        const SizedBox(height: 8),
        Text(hint, key: hintKey, textAlign: TextAlign.center, style: hintStyle),
      ],
    );
  }
}
