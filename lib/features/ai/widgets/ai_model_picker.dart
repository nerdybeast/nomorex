import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/responsive_layout.dart';
import '../core/ai_model.dart';
import '../core/ai_models_provider.dart';
import '../core/ai_provider.dart';
import '../providers/ai_key_check_provider.dart';

/// Which of [provider]'s models reads imports: Recommended, which follows what
/// the admins recommend, or one model by name. A sheet on a phone, a menu on
/// wider screens, and only a name when there's nothing to choose.
class AiModelPicker extends ConsumerWidget {
  const AiModelPicker({super.key, required this.provider});

  final CloudAiProvider provider;

  Future<void> _pick(WidgetRef ref, AiModel? model) async {
    // The last check was of the other model.
    ref.read(aiKeyCheckProvider.notifier).clear(provider);
    await ref.read(aiModelPicksProvider.notifier).pick(provider, model);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = NomorexTokens.of(context);
    final choice = ref.watch(aiModelChoiceProvider(provider)).value;
    final Widget body;
    if (choice == null) {
      body = Text('Loading models…', style: tokens.bodySmall);
    } else if (choice.models.length < 2) {
      body = Text(
        choice.current.displayName,
        key: const Key('ai_model_only'),
        style: Theme.of(context).textTheme.titleSmall,
      );
    } else {
      final options = _optionsOf(choice);
      body = isMobile(context)
          ? _Field(choice: choice, onTap: () => _openSheet(context, ref, options, choice.picked?.apiName))
          : _Menu(choice: choice, options: options, onPick: (o) => _pick(ref, o.model));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Model', style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 6),
        body,
      ],
    );
  }

  Future<void> _openSheet(BuildContext context, WidgetRef ref, List<_Option> options, String? picked) async {
    final chosen = await showModalBottomSheet<_Option>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${provider.label} model', style: Theme.of(ctx).textTheme.titleMedium),
                    const SizedBox(height: 2),
                    Text(
                      'Reads your imports, with your ${provider.label} key.',
                      style: NomorexTokens.of(ctx).bodySmall,
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              for (final o in options)
                InkWell(
                  key: o.key,
                  onTap: () => Navigator.pop(ctx, o),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                    child: _OptionContent(option: o, selected: o.model?.apiName == picked),
                  ),
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
    if (chosen != null) await _pick(ref, chosen.model);
  }
}

/// One line of the picker; [model] is null for Recommended.
class _Option {
  const _Option(this.name, this.detail, {this.model});

  final String name;
  final String detail;
  final AiModel? model;

  Key get key => Key('ai_model_option_${model?.apiName ?? 'recommended'}');
}

List<_Option> _optionsOf(AiModelChoice choice) => [
  _Option(
    'Recommended',
    '${choice.recommended.displayName} for now. Changes when we recommend a newer one.',
  ),
  for (final m in choice.models)
    _Option(m.displayName, m.isPublic ? _staysOn(m.note) : 'Only admins and testers see this.', model: m),
];

/// The admin's note, then what picking a model by name means.
String _staysOn(String? note) {
  final text = note?.trim() ?? '';
  if (text.isEmpty) return 'Stays on this model.';
  return '$text${RegExp(r'[.!?]$').hasMatch(text) ? '' : '.'} Stays on this model.';
}

class _OptionContent extends StatelessWidget {
  const _OptionContent({required this.option, required this.selected});

  final _Option option;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    return MergeSemantics(
      child: Semantics(
        inMutuallyExclusiveGroup: true,
        checked: selected,
        child: Row(
          children: [
            Icon(
              selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
              size: 20,
              color: selected ? tokens.palette.primaryText : tokens.palette.borderControl,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(option.name, style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text(option.detail, style: tokens.bodySmall),
                ],
              ),
            ),
            if (option.model?.isPublic == false) ...[const SizedBox(width: 8), const _TestingPill()],
          ],
        ),
      ),
    );
  }
}

/// The current choice, drawn like a field that opens the list.
class _Field extends StatelessWidget {
  const _Field({required this.choice, required this.onTap, this.expanded});

  final AiModelChoice choice;
  final VoidCallback onTap;
  final bool? expanded;

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    final palette = tokens.palette;
    final picked = choice.picked;
    final radius = BorderRadius.circular(NomorexSizes.radiusMd);
    return MergeSemantics(
      child: Semantics(
        button: true,
        expanded: expanded,
        label: 'Model',
        child: Material(
          color: palette.bg2,
          shape: RoundedRectangleBorder(side: BorderSide(color: palette.borderControl), borderRadius: radius),
          child: InkWell(
            key: const Key('ai_model_picker'),
            borderRadius: radius,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(picked?.displayName ?? 'Recommended', style: Theme.of(context).textTheme.titleSmall),
                        Text(
                          picked == null ? choice.recommended.displayName : 'Stays on this model',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: palette.fg3),
                        ),
                      ],
                    ),
                  ),
                  if (picked?.isPublic == false) ...[const _TestingPill(), const SizedBox(width: 8)],
                  Icon(Icons.expand_more, size: 20, color: palette.fg2),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Menu extends StatelessWidget {
  const _Menu({required this.choice, required this.options, required this.onPick});

  final AiModelChoice choice;
  final List<_Option> options;
  final ValueChanged<_Option> onPick;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => MenuAnchor(
      alignmentOffset: const Offset(0, 4),
      menuChildren: [
        for (final o in options)
          MenuItemButton(
            key: o.key,
            style: const ButtonStyle(padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12, vertical: 10))),
            onPressed: () => onPick(o),
            child: SizedBox(
              // As wide as the field, less the item's own padding.
              width: constraints.maxWidth - 24,
              child: _OptionContent(option: o, selected: o.model?.apiName == choice.picked?.apiName),
            ),
          ),
      ],
      builder: (context, controller, _) => _Field(
        choice: choice,
        expanded: controller.isOpen,
        onTap: () => controller.isOpen ? controller.close() : controller.open(),
      ),
    ),
  );
}

/// Neutral on purpose: blue is kept for the current max.
class _TestingPill extends StatelessWidget {
  const _TestingPill();

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        border: Border.all(color: tokens.palette.borderDefault),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text('Testing', style: Theme.of(context).textTheme.labelSmall?.copyWith(color: tokens.fg2)),
    );
  }
}
