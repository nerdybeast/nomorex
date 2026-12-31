import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/action_sheet.dart';
import '../../../shared/widgets/list_group.dart';
import '../../../shared/widgets/responsive_layout.dart';
import '../../../shared/widgets/start_option_tile.dart';
import '../../ai/providers/ai_import_path_provider.dart';
import '../../community/models/community_tab_request.dart';
import '../../shell/nav_section.dart';

/// What a Training view can add, and the ways to add it.
enum TrainingAddKind {
  program(
    noun: 'program',
    keyPrefix: 'programs',
    newLabel: 'New program',
    newRoute: AppConstants.routeProgramNew,
    community: CommunityTab.programs,
  ),
  workout(
    noun: 'workout',
    keyPrefix: 'workouts',
    newLabel: 'New workout',
    newRoute: AppConstants.routeWorkoutNew,
    community: CommunityTab.workouts,
  ),

  /// Logged one at a time or imported; there's none to find in Community.
  pr(
    noun: 'PR',
    keyPrefix: 'prs',
    newLabel: 'New PR',
    newRoute: AppConstants.routeAddPr,
    importRoute: AppConstants.routeAiImportPrs,
  );

  const TrainingAddKind({
    required this.noun,
    required this.keyPrefix,
    required this.newLabel,
    required this.newRoute,
    this.importRoute = AppConstants.routeAiImport,
    this.community,
  });

  final String noun;
  final String keyPrefix;
  final String newLabel;
  final String newRoute;
  final String importRoute;
  final CommunityTab? community;

  /// "Import a program", "Import PRs".
  String get importLabel => this == pr ? 'Import PRs' : 'Import a $noun';
}

enum _AddAction { build, log, import, community }

/// The add control beside a Training view's search, so it stays in place
/// however long the list grows. On a phone it's a "+" opening every way to add
/// (a PR, when it can't be imported, has only one, so it goes straight there). Wider, the labelled New button
/// takes one click, with Import beside it; Community is in the sidebar.
class TrainingAddControls extends ConsumerWidget {
  const TrainingAddControls({super.key, required this.kind, this.quiet = false});

  final TrainingAddKind kind;

  /// Steps the wide New button down to the neutral style, when something else
  /// on the page holds the orange.
  final bool quiet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = NomorexTokens.of(context);
    final importable = ref.watch(aiImportAvailableProvider);
    const square = Size.square(NomorexSizes.touchTarget);
    final iconStyle = IconButton.styleFrom(
      minimumSize: square,
      backgroundColor: tokens.palette.bg2,
      side: BorderSide(color: tokens.palette.borderDefault),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(NomorexSizes.radiusMd)),
    );

    if (isMobile(context)) {
      return IconButton(
        key: Key('${kind.keyPrefix}_add'),
        style: iconStyle,
        icon: const Icon(Icons.add),
        tooltip: 'Add a ${kind.noun}',
        onPressed: kind.community == null && !importable
            ? () => context.push(kind.newRoute)
            : () => _showWays(context, importable: importable),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (importable) ...[
          IconButton(
            key: Key('${kind.keyPrefix}_import'),
            style: iconStyle,
            icon: Icon(kAiImportAction.icon),
            tooltip: kind.importLabel,
            onPressed: () => context.push(kind.importRoute),
          ),
          const SizedBox(width: 8),
        ],
        // Keyed by its role so a change of style (when the runs load) swaps
        // the button rather than animating between two text styles, which
        // Flutter can't interpolate.
        KeyedSubtree(
          key: ValueKey(quiet),
          child: FilledButton.icon(
            key: Key('${kind.keyPrefix}_new'),
            style: (quiet ? tokens.secondaryButtonStyle : const ButtonStyle())
                .copyWith(minimumSize: const WidgetStatePropertyAll(Size(0, NomorexSizes.touchTarget))),
            onPressed: () => context.push(kind.newRoute),
            icon: const Icon(Icons.add, size: 18),
            label: Text(kind.newLabel),
          ),
        ),
      ],
    );
  }

  Future<void> _showWays(BuildContext context, {required bool importable}) async {
    final action = await showActionSheet<_AddAction>(
      context,
      title: kind == TrainingAddKind.pr ? 'Add PRs' : 'Add a ${kind.noun}',
      actions: [
        SheetAction(_AddAction.build, kind == TrainingAddKind.pr ? 'Add a PR' : 'Build a ${kind.noun}', Icons.add),
        if (kind == TrainingAddKind.workout)
          SheetAction(_AddAction.log, kLogWorkoutAction.label, kLogWorkoutAction.icon),
        if (importable) SheetAction(_AddAction.import, kind.importLabel, kAiImportAction.icon),
        if (kind.community != null)
          SheetAction(_AddAction.community, 'Find in Community', NavSection.community.icon),
      ],
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case _AddAction.build:
        context.push(kind.newRoute);
      case _AddAction.log:
        context.push(kLogWorkoutAction.route);
      case _AddAction.import:
        context.push(kind.importRoute);
      case _AddAction.community:
        openCommunity(context, kind.community!);
    }
  }
}

/// The ways in, spelled out under an empty list. Import leads, as it does in
/// Home's getting started. Building is listed only on a phone: wider, the New
/// button beside search already offers it.
class TrainingStartOptions extends ConsumerWidget {
  const TrainingStartOptions({super.key, required this.kind});

  final TrainingAddKind kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final noun = kind.noun;
    final importable = ref.watch(aiImportAvailableProvider);
    return ListGroup(
      key: Key('${kind.keyPrefix}_start'),
      header: ListGroupHeader(title: 'Add a $noun'),
      children: [
        if (importable)
          StartOptionTile(
            key: Key('${kind.keyPrefix}_start_import'),
            icon: kAiImportAction.icon,
            title: 'Import a $noun',
            detail: "From a PDF or photos of your coach's sheet.",
            onTap: () => context.push(kAiImportAction.route),
          ),
        if (isMobile(context))
          StartOptionTile(
            key: Key('${kind.keyPrefix}_start_build'),
            icon: Icons.add,
            title: 'Build a $noun',
            detail: 'Start from scratch with your own exercises and sets.',
            onTap: () => context.push(kind.newRoute),
          ),
        if (kind == TrainingAddKind.workout)
          StartOptionTile(
            key: const Key('workouts_start_log'),
            icon: kLogWorkoutAction.icon,
            title: kLogWorkoutAction.label,
            detail: kLogWorkoutAction.detail!,
            onTap: () => context.push(kLogWorkoutAction.route),
          ),
        StartOptionTile(
          key: Key('${kind.keyPrefix}_start_community'),
          icon: NavSection.community.icon,
          title: 'Find a $noun in Community',
          detail: 'Save your own copy of a $noun someone shared.',
          onTap: () => openCommunity(context, kind.community!),
        ),
      ],
    );
  }
}

/// An empty Maxes view while PRs can be imported (#251): someone new to the
/// app usually has theirs written down somewhere. Typing one in is listed only
/// on a phone, as in [TrainingStartOptions].
class PrStartOptions extends StatelessWidget {
  const PrStartOptions({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      key: const Key('prs_start'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        Semantics(header: true, child: Text('Bring your PRs with you', style: theme.textTheme.titleLarge)),
        const SizedBox(height: 4),
        Text(
          'They turn every %1RM set into a weight on the bar.',
          style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 16),
        ListGroup(
          children: [
            StartOptionTile(
              key: const Key('prs_start_import'),
              icon: kAiImportAction.icon,
              title: 'Import PRs',
              detail: 'From photos of a notebook, a PDF, or screenshots of another app.',
              onTap: () => context.push(AppConstants.routeAiImportPrs),
            ),
            if (isMobile(context))
              StartOptionTile(
                key: const Key('prs_start_add'),
                icon: Icons.add,
                title: 'Add a PR',
                detail: 'Type them in, one lift at a time.',
                onTap: () => context.push(AppConstants.routeAddPr),
              ),
          ],
        ),
      ],
    );
  }
}
