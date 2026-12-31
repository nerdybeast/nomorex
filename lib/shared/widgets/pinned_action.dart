import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import 'responsive_layout.dart';

/// A screen's main button, pinned under its scrolling content on the floor
/// color. For `Scaffold.bottomNavigationBar`: full width on a phone, at the
/// content's right edge on a wider screen.
class PinnedAction extends StatelessWidget {
  const PinnedAction({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = NomorexTokens.of(context).palette;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.bg0,
        border: Border(top: BorderSide(color: palette.borderSubtle)),
      ),
      child: SafeArea(
        top: false,
        // Above the keyboard, as the content it saves is.
        child: Padding(
          padding: contentPadding(context, top: 12, bottom: 12) +
              EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
          child: isMobile(context)
              ? SizedBox(width: double.infinity, child: child)
              : Align(alignment: Alignment.centerRight, heightFactor: 1, child: child),
        ),
      ),
    );
  }
}
