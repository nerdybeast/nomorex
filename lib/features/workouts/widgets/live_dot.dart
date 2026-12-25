import 'package:material_ui/material_ui.dart';
import '../../../core/theme/app_theme.dart';

/// The 8px status dot of a started workout: orange with a soft ring while
/// it's running, grey while it's paused.
class LiveDot extends StatelessWidget {
  const LiveDot({super.key, required this.isLive});

  final bool isLive;

  @override
  Widget build(BuildContext context) {
    final palette = NomorexTokens.of(context).palette;
    return Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: isLive ? palette.primary : palette.fg3,
        boxShadow: isLive ? [BoxShadow(color: palette.primarySubtle, spreadRadius: 3)] : null,
      ),
    );
  }
}
