import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/list_group.dart';
import '../../../shared/widgets/load_failure.dart';
import '../../../shared/widgets/responsive_layout.dart';
import '../../ai/core/ai_provider.dart';
import '../models/admin_ai_model.dart';
import '../providers/admin_ai_models_provider.dart';
import '../widgets/admin_gate.dart';

/// The AI models lifters can run with their own key, by provider. A row opens
/// the model's form ([AdminAiModelScreen]).
class AdminAiModelsScreen extends ConsumerWidget {
  const AdminAiModelsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final models = ref.watch(adminAiModelsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('AI models')),
      body: AdminGate(
        child: SafeArea(
          child: models.whenLoaded(
            data: (models) => _Models(models: models),
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, _) => LoadFailureView(
              title: "Couldn't load the AI models",
              retrying: models.retrying,
              onRetry: () => ref.invalidate(adminAiModelsProvider),
            ),
          ),
        ),
      ),
    );
  }
}

class _Models extends StatelessWidget {
  const _Models({required this.models});

  final List<AdminAiModel> models;

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    return ListView(
      padding: contentPadding(context),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Models lifters can use with their own key. New ones start with admins and testers.',
                style: tokens.bodySmall,
              ),
            ),
            const SizedBox(width: 12),
            FilledButton.icon(
              key: const Key('admin_ai_models_add'),
              // The theme's filled buttons are full-width; in a Row that's infinite.
              style: FilledButton.styleFrom(minimumSize: const Size(0, NomorexSizes.controlHeightLg)),
              onPressed: () => context.push(AppConstants.routeAdminAiModelNew),
              icon: const Icon(Icons.add),
              label: const Text('Add'),
            ),
          ],
        ),
        for (final provider in CloudAiProvider.values)
          ListGroup(
            key: ValueKey('admin_ai_models_${provider.id}'),
            margin: const EdgeInsets.only(top: 16),
            header: ListGroupHeader(title: provider.label),
            children: [
              for (final m in models)
                if (m.provider == provider) _ModelRow(model: m),
              if (!models.any((m) => m.provider == provider))
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text('No models yet.', style: tokens.bodySmall),
                ),
            ],
          ),
      ],
    );
  }
}

class _ModelRow extends StatelessWidget {
  const _ModelRow({required this.model});

  final AdminAiModel model;

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    return Semantics(
      button: true,
      child: GroupableTile(
        key: ValueKey('admin_ai_model_${model.apiName}'),
        onTap: () => context.push(AppConstants.routeAdminAiModel(model.id)),
        padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(model.displayName, style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text(model.apiName, style: tokens.weightXs.copyWith(color: tokens.fg3)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (model.isRecommended)
              const _StatePill('Recommended', accent: true)
            else if (model.audience == AiModelAudience.testers)
              const _StatePill('Testing')
            else if (model.audience == AiModelAudience.off)
              const _StatePill('Off'),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right, size: 20, color: tokens.fg3),
          ],
        ),
      ),
    );
  }
}

/// A model's state at the end of its row. Only Recommended takes the accent;
/// blue is kept for the current max.
class _StatePill extends StatelessWidget {
  const _StatePill(this.label, {this.accent = false});

  final String label;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: accent ? tokens.palette.primarySubtle : null,
        border: Border.all(color: accent ? Colors.transparent : tokens.palette.borderDefault),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: accent ? tokens.palette.primaryText : tokens.fg2,
        ),
      ),
    );
  }
}
