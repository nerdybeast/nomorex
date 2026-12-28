import 'package:material_ui/material_ui.dart';

import 'responsive_layout.dart';

/// Shows an explainer: a bottom sheet on a phone, a centered panel wider.
/// [body] scrolls itself and has its own way to close.
Future<void> showInfoSheet(BuildContext context, Widget body) {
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
