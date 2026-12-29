import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../core/ai_models_provider.dart';
import '../core/ai_provider.dart';

/// Says that the model the lifter picked for [provider] is gone and which one
/// runs instead, until they press OK (which picks Recommended). Nothing while
/// their pick still runs.
///
/// On the Import screen ([onImport]) it also offers Change model.
class AiModelMovedNotice extends ConsumerWidget {
  const AiModelMovedNotice({super.key, required this.provider, this.inUse = true, this.onImport = false});

  final CloudAiProvider provider;

  /// Whether imports run with [provider] now.
  final bool inUse;
  final bool onImport;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final choice = ref.watch(aiModelChoiceProvider(provider)).value;
    final gone = choice?.movedFrom;
    if (choice == null || gone == null) return const SizedBox.shrink();
    final tokens = NomorexTokens.of(context);
    final palette = tokens.palette;
    void dismiss() => ref.read(aiModelPicksProvider.notifier).pick(provider, null);

    final message = Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '$gone is no longer available. ',
            style: TextStyle(color: palette.fg1, fontWeight: FontWeight.w500),
          ),
          TextSpan(
            text:
                '${inUse ? 'Your imports now use' : '${provider.label} now uses'} ${choice.current.displayName}. '
                'Prices differ between models.',
          ),
        ],
      ),
      style: tokens.bodySmall,
    );
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        key: const Key('ai_model_moved'),
        margin: EdgeInsets.only(bottom: onImport ? 16 : 12),
        padding: onImport ? const EdgeInsets.fromLTRB(16, 12, 16, 12) : const EdgeInsets.fromLTRB(12, 8, 4, 8),
        decoration: BoxDecoration(
          color: onImport ? palette.bg1 : palette.bg0,
          border: Border.all(color: palette.borderSubtle),
          borderRadius: BorderRadius.circular(onImport ? NomorexSizes.radiusLg : NomorexSizes.radiusMd),
        ),
        child: onImport
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  message,
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton(
                          key: const Key('ai_model_moved_change'),
                          style: tokens.secondaryButtonStyle,
                          onPressed: () => context.push(AppConstants.routeAiAssistant),
                          child: const Text('Change model'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton(
                          key: const Key('ai_model_moved_ok'),
                          style: tokens.secondaryButtonStyle,
                          onPressed: dismiss,
                          child: const Text('OK'),
                        ),
                      ),
                    ],
                  ),
                ],
              )
            : Row(
                children: [
                  Icon(Icons.info_outline, size: 18, color: palette.fg3),
                  const SizedBox(width: 10),
                  Expanded(child: message),
                  TextButton(key: const Key('ai_model_moved_ok'), onPressed: dismiss, child: const Text('OK')),
                ],
              ),
      ),
    );
  }
}
