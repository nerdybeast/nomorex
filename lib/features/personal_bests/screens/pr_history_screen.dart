import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../models/personal_best.dart';
import '../providers/personal_bests_provider.dart';
import '../providers/pr_history_provider.dart';
import '../../../shared/widgets/confirm_dialog.dart';
import '../../../shared/widgets/list_group.dart';
import '../../../shared/widgets/load_failure.dart';
import '../../../shared/widgets/page_action.dart';
import '../../exercises/providers/exercises_provider.dart';
import '../utils/current_max.dart';
import '../utils/lift_labels.dart';
import '../utils/pr_records.dart';
import '../widgets/current_max_section.dart';
import '../widgets/max_vs_pr_info.dart';
import '../widgets/pr_progression.dart';
import '../widgets/update_max_sheet.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/utils/one_rep_max_formula.dart';
import '../../../core/utils/weight_converter.dart';
import '../../../core/utils/date_formatter.dart';
import '../../profile/providers/profile_provider.dart';
import '../../../shared/widgets/responsive_layout.dart';
import '../../shell/widgets/breadcrumb_title.dart';

/// Below this much content width the current max sits between Add PR and the
/// graph; from it up, in a column beside them.
const double _kTwoColumnWidth = 720;

/// One lift's PR history (#249): its all-time PR, the graph, and every time
/// the lifter beat their best. The current max, which drives percentages, has
/// its own section and never appears in the list.
class PrHistoryScreen extends ConsumerWidget {
  const PrHistoryScreen({super.key, required this.exerciseId});
  final String exerciseId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entriesAsync = ref.watch(personalBestsProvider);
    return Scaffold(
      appBar: AppBar(title: const BreadcrumbTitle(title: 'PR history')),
      body: entriesAsync.whenLoaded(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => LoadFailureView(
          title: "Couldn't load your PR history",
          retrying: entriesAsync.retrying,
          onRetry: () => ref.invalidate(personalBestsProvider),
        ),
        data: (_) => _body(context, ref),
      ),
    );
  }

  Widget _body(BuildContext context, WidgetRef ref) {
    final entries = ref.watch(prHistoryProvider(exerciseId));
    final unit = ref.watch(unitPreferenceProvider);
    final formula = ref.watch(oneRepMaxFormulaProvider);
    final theme = Theme.of(context);

    if (entries.isEmpty) {
      final name = ref.watch(exercisesProvider).asData?.value.where((e) => e.id == exerciseId).firstOrNull?.name;
      return ListView(
        padding: contentPadding(context),
        children: [
          if (name != null) ...[
            Text(name, style: theme.textTheme.headlineMedium),
            const SizedBox(height: 12),
          ],
          Text(
            "Add the heaviest weight you've lifted, even if it was years ago. It also becomes your current max, "
            'which you can lower afterwards.',
            key: const Key('pr_history_empty'),
            style: theme.textTheme.bodyMedium?.copyWith(color: NomorexTokens.of(context).fg2),
          ),
          const SizedBox(height: 20),
          PageAction(
            buttonKey: const Key('pr_history_add'),
            icon: Icons.add,
            label: 'Add your first PR',
            onPressed: () => context.push(AppConstants.routeAddPrForExercise(exerciseId)),
          ),
        ],
      );
    }

    final name = entries.first.exerciseName;
    final maxes = liftMaxes(entries, formula);
    final records = prRecords(entries);

    return ListView(
      padding: contentPadding(context),
      children: [
        Text(name, style: theme.textTheme.headlineMedium),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= _kTwoColumnWidth;
            final current = CurrentMaxSection(
              maxes: maxes,
              unit: unit,
              onUpdate: () => showUpdateMaxSheet(
                context,
                exerciseId: exerciseId,
                exerciseName: name,
                from: maxes?.entry,
                pr: records.lastOrNull,
              ),
            );
            final prs = _PrSection(
              exerciseId: exerciseId,
              entries: entries,
              records: records,
              unit: unit,
              formula: formula,
              currentMax: wide ? null : current,
              onDelete: (pr) => _delete(context, ref, pr, entries, unit, formula),
            );
            if (!wide) return prs;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: prs),
                const SizedBox(width: 32),
                SizedBox(
                  width: 280,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      current,
                      const SizedBox(height: 12),
                      const MaxVsPrPrompt(alignment: WrapAlignment.start),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    PersonalBest pr,
    List<PersonalBest> entries,
    String unit,
    OneRepMaxFormula formula,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final gone = withRepeats(pr, entries);
    final left = [
      for (final e in entries)
        if (!gone.any((g) => g.id == e.id)) e,
    ];
    final prBefore = allTimePr(entries);
    final prAfter = allTimePr(left);
    final maxBefore = liftMaxes(entries, formula)?.max;
    final maxAfter = liftMaxes(left, formula)?.max;
    String lift(PersonalBest? p) => p == null ? 'none' : liftLabel(p.weightKg, p.reps, unit);
    final changes = [
      if (prBefore?.id != prAfter?.id) ('All-time PR', lift(prBefore), lift(prAfter)),
      if (maxBefore != null && (maxAfter == null || (maxBefore.kg - maxAfter.kg).abs() >= kSameLiftToleranceKg))
        (
          'Current max',
          formatShortWeight(maxBefore.kg, unit),
          maxAfter == null
              ? 'none'
              : '${formatShortWeight(maxAfter.kg, unit)}${maxAfter.isEstimated ? ' (est.)' : ''}',
        ),
    ];
    final maxChanges = changes.any((c) => c.$1 == 'Current max');

    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete this PR?',
      message: 'This removes ${formatShortWeight(pr.weightKg, unit)} × ${repsLabel(pr.reps)} from ${formatDate(pr.date)}.'
          '${changes.isEmpty ? '' : changes.length == 1 ? ' This changes with it:' : ' Two numbers change with it:'}',
      details: changes.isEmpty ? null : _Changes(changes: changes, loadsFollow: maxChanges),
      confirmLabel: 'Delete PR',
    );
    if (!confirmed) return;
    try {
      await ref.read(personalBestsProvider.notifier).deletePrs([for (final g in gone) g.id]);
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text("Couldn't delete it. Check your connection and try again.")));
    }
  }
}

/// What a delete changes: "All-time PR  315 lbs × 1 → 305 lbs × 2".
class _Changes extends StatelessWidget {
  const _Changes({required this.changes, required this.loadsFollow});

  final List<(String, String, String)> changes;
  final bool loadsFollow;

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    return Column(
      key: const Key('pr_delete_changes'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (label, before, after) in changes)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: tokens.bodySmall),
                Text('$before → $after', style: tokens.weight.copyWith(color: tokens.palette.fg1)),
              ],
            ),
          ),
        if (loadsFollow) Text('Loads in your programs follow it.', style: tokens.bodySmall),
      ],
    );
  }
}

/// The all-time PR, Add PR, the current max on a phone, the graph and the
/// history.
class _PrSection extends StatelessWidget {
  const _PrSection({
    required this.exerciseId,
    required this.entries,
    required this.records,
    required this.unit,
    required this.formula,
    required this.currentMax,
    required this.onDelete,
  });

  final String exerciseId;
  final List<PersonalBest> entries;

  /// Oldest first.
  final List<PersonalBest> records;
  final String unit;
  final OneRepMaxFormula formula;

  /// Null when it has a column of its own.
  final Widget? currentMax;
  final ValueChanged<PersonalBest> onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    final palette = tokens.palette;
    final pr = records.lastOrNull;

    final heading = Column(
      key: const Key('pr_history_all_time'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.emoji_events_outlined, size: 18, color: palette.primaryText),
            const SizedBox(width: 6),
            Semantics(header: true, child: Text('All-time PR', style: theme.textTheme.titleSmall)),
          ],
        ),
        const SizedBox(height: 4),
        if (pr == null)
          Text('No PR yet', style: tokens.bodySmall)
        else ...[
          // Scales down rather than breaking "315 lbs / 142.9 kg" in two.
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              formatWeightForPreference(pr.weightKg, unit),
              style: tokens.weightLg.copyWith(fontSize: 24, height: 32 / 24, color: palette.fg1),
            ),
          ),
          Text(
            '${repsLabel(pr.reps)} · ${formatDate(pr.date)}',
            style: theme.textTheme.bodySmall?.copyWith(color: palette.fg2),
          ),
        ],
      ],
    );
    final add = PageAction(
      buttonKey: const Key('pr_history_add'),
      icon: Icons.add,
      label: 'Add PR',
      // Starts from the PR, since a new one is usually a small step up.
      onPressed: () => context.push(
        AppConstants.routeAddPrForExercise(exerciseId, weightKg: pr?.weightKg, reps: pr?.reps),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isMobile(context)) ...[
          heading,
          const SizedBox(height: 16),
          add,
        ] else
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [Expanded(child: heading), const SizedBox(width: 16), add],
          ),
        if (currentMax != null) ...[
          const SizedBox(height: 20),
          currentMax!,
          const SizedBox(height: 4),
          const MaxVsPrPrompt(),
          const SizedBox(height: 12),
        ] else
          const SizedBox(height: 24),
        PrProgression(entries: entries, formula: formula, unitPreference: unit, now: DateTime.now()),
        if (records.isNotEmpty) ...[
          const SizedBox(height: 28),
          Semantics(header: true, child: Text('Every time you beat your best', style: theme.textTheme.titleSmall)),
          const SizedBox(height: 8),
          ListGroup(
            children: [
              for (var i = records.length - 1; i >= 0; i--)
                _RecordRow(
                  key: ValueKey('pr_record_${records[i].id}'),
                  pr: records[i],
                  gain: prGainLabel(records[i], i == 0 ? null : records[i - 1], unit),
                  unit: unit,
                  onDelete: () => onDelete(records[i]),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _RecordRow extends StatelessWidget {
  const _RecordRow({super.key, required this.pr, required this.gain, required this.unit, required this.onDelete});

  final PersonalBest pr;
  final String gain;
  final String unit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    final palette = tokens.palette;
    final note = pr.notes?.trim() ?? '';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 6, 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        formatWeightForPreference(pr.weightKg, unit),
                        style: tokens.weight.copyWith(color: palette.fg1),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(gain, style: tokens.weightSm.copyWith(color: palette.fg3)),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  [repsLabel(pr.reps), formatDate(pr.date), ?pr.sourceWorkoutTitle].join(' · '),
                  style: theme.textTheme.bodySmall?.copyWith(color: palette.fg2),
                ),
                if (note.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(note, style: tokens.bodySmall),
                ],
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline, size: 20),
            tooltip: 'Delete ${liftLabel(pr.weightKg, pr.reps, unit)}',
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}
