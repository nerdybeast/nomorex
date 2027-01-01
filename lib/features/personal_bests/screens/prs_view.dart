import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../providers/my_prs_grouped_provider.dart';
import '../providers/personal_bests_provider.dart';
import '../../../shared/widgets/dashboard_empty_state_card.dart';
import '../models/personal_best.dart';
import '../utils/current_max.dart';
import '../widgets/max_card.dart';
import '../widgets/max_suggestion_card.dart';
import '../widgets/max_vs_pr_info.dart';
import '../providers/max_suggestion_keeps_provider.dart';
import '../utils/max_evidence.dart';
import '../utils/pr_records.dart';
import '../../ai/providers/ai_import_path_provider.dart';
import '../../workouts/models/workout.dart';
import '../../workouts/providers/finished_workouts_provider.dart';
import '../widgets/update_max_sheet.dart';
import '../../../shared/widgets/responsive_layout.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/utils/weight_converter.dart';
import '../../training/widgets/training_add.dart';
import '../../training/widgets/training_search.dart';
import '../../profile/providers/profile_provider.dart';
import '../../../shared/widgets/load_failure.dart';

/// Training's Maxes view: search and a card per lift, each showing its
/// all-time PR and current max (#249). It has no app bar of its
/// own; `TrainingScreen` supplies one, calling [refresh] and [isRefreshing]
/// for its Refresh action.
class PrsView extends ConsumerStatefulWidget {
  const PrsView({super.key});

  static bool isRefreshing(WidgetRef ref) => ref.watch(personalBestsProvider).isRefreshing;

  static void refresh(WidgetRef ref) => ref.read(personalBestsProvider.notifier).refresh();

  @override
  ConsumerState<PrsView> createState() => _PrsViewState();
}

class _PrsViewState extends ConsumerState<PrsView> {
  final _search = TextEditingController();
  String _searchQuery = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// "Still right?" → Yes: saves the same numbers as today's current max,
  /// with Undo.
  Future<void> _keep(PersonalBest entry) async {
    final notifier = ref.read(personalBestsProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final id = await notifier.confirmCurrentMax(entry);
      messenger.showSnackBar(
        SnackBar(
          content: Text('Kept as your current max for ${entry.exerciseName}'),
          persist: false,
          action: id == null ? null : SnackBarAction(label: 'Undo', onPressed: () => notifier.deletePr(id)),
        ),
      );
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text("Couldn't save. Check your connection and try again.")));
    }
  }

  /// A suggestion's Use: saves it as a current max taken from the sets, with
  /// Undo.
  Future<void> _useSuggestion(String exerciseId, String name, MaxSuggestion suggestion, String unit) async {
    final notifier = ref.read(personalBestsProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    final kg = roundSuggestedMaxKg(suggestion.kg, unit);
    try {
      final id = await notifier.acceptSuggestedMax(exerciseId: exerciseId, weightKg: kg, sourceWorkoutSetId: suggestion.sourceSetId);
      messenger.showSnackBar(
        SnackBar(
          content: Text('Current max for $name set to ${formatWeightForPreference(kg, unit)}'),
          persist: false,
          action: id == null ? null : SnackBarAction(label: 'Undo', onPressed: () => notifier.deletePr(id)),
        ),
      );
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text("Couldn't save. Check your connection and try again.")));
    }
  }

  /// A suggestion's Keep: quiet it until newer sets arrive, with Undo.
  Future<void> _keepOverSuggestion(String exerciseId, String unit, MaxSuggestion suggestion) async {
    final keeps = ref.read(maxSuggestionKeepsProvider.notifier);
    final previous = (await ref.read(maxSuggestionKeepsProvider.future))[exerciseId];
    await keeps.keep(exerciseId, DateTime.now());
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Keeping ${formatWeightForPreference(suggestion.currentKg, unit)}. '
          "We'll ask again if more sets point ${suggestion.lower ? 'lower' : 'higher'}.",
        ),
        persist: false,
        action: SnackBarAction(label: 'Undo', onPressed: () => keeps.undo(exerciseId, previous)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final grouped = ref.watch(myPrsGroupedProvider);
    final prsAsync = ref.watch(personalBestsProvider);
    final unit = ref.watch(unitPreferenceProvider);
    final formula = ref.watch(oneRepMaxFormulaProvider);

    // Filter by search query
    final filtered = _searchQuery.isEmpty
        ? grouped
        : Map.fromEntries(
            grouped.entries.where(
              (e) => e.key.toLowerCase().contains(_searchQuery.toLowerCase()),
            ),
          );

    return Column(
        children: [
          Padding(
            padding: contentPadding(context, top: 12, bottom: 0),
            child: Row(
              children: [
                Expanded(
                  child: TrainingSearchField(
                    keyPrefix: 'prs',
                    controller: _search,
                    hint: 'Search lifts…',
                    onChanged: (v) => setState(() => _searchQuery = v),
                  ),
                ),
                const SizedBox(width: 8),
                const TrainingAddControls(kind: TrainingAddKind.pr),
              ],
            ),
          ),
          Expanded(
            child: prsAsync.whenLoaded(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, _) => LoadFailureView(
                title: "Couldn't load your maxes",
                retrying: prsAsync.retrying,
                onRetry: () => ref.invalidate(personalBestsProvider),
              ),
              data: (_) {
                if (grouped.isEmpty) {
                  return ListView(
                    key: const Key('prs_empty'),
                    padding: shellListPadding(context),
                    children: [
                      if (ref.watch(aiImportAvailableProvider))
                        const PrStartOptions()
                      else
                        DashboardEmptyStateCard(
                        ctaStyle: EmptyStateCtaStyle.link,
                        icon: Icons.emoji_events_outlined,
                        title: 'No maxes yet',
                        message: 'Add a max to turn every %1RM set into a weight on the bar.',
                        // Wider, New PR sits beside search already.
                        ctaLabel: isMobile(context) ? 'Log your first PR' : null,
                        onCta: isMobile(context) ? () => context.push(AppConstants.routeAddPr) : null,
                      ),
                    ],
                  );
                }
                if (filtered.isEmpty) {
                  return NoSearchResults(
                    keyPrefix: 'prs',
                    message: 'No lifts match "$_searchQuery".',
                    onClear: () {
                      _search.clear();
                      setState(() => _searchQuery = '');
                    },
                  );
                }
                // A card per lift: the all-time PR large, the current max
                // beneath it (#249). The graph lives in the lift's history.
                final now = DateTime.now();
                // Suggestions wait for the history to load; a failure just
                // shows none.
                final workouts = ref.watch(maxEvidenceWorkoutsProvider).asData?.value ?? const <Workout>[];
                final keeps = ref.watch(maxSuggestionKeepsProvider).asData?.value ?? const <String, DateTime>{};
                return ListView(
                  padding: shellListPadding(context),
                  children: [
                    const MaxVsPrPrompt(),
                    const SizedBox(height: 4),
                    for (final entry in filtered.entries) ...[
                      if ((allTimePr(entry.value), liftMaxes(entry.value, formula)) case (final pr, final maxes)
                          when pr != null || maxes != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: MaxCard(
                            key: ValueKey('max_card_${(maxes?.entry ?? pr)!.exerciseId}'),
                            exerciseName: entry.key,
                            pr: pr,
                            maxes: maxes,
                            unit: unit,
                            now: now,
                            onTap: () => context.push(AppConstants.routePrHistory((maxes?.entry ?? pr)!.exerciseId)),
                            onKeep: maxes == null ? null : () => _keep(maxes.entry),
                            onUpdate: maxes == null
                                ? null
                                : () => showUpdateMaxSheet(
                                      context,
                                      exerciseId: maxes.entry.exerciseId,
                                      exerciseName: entry.key,
                                      from: maxes.entry,
                                      pr: pr,
                                    ),
                          ),
                        ),
                      if (liftMaxes(entry.value, formula) case final maxes?)
                        if (liftSuggestion(
                          maxes: maxes,
                          workouts: workouts,
                          exerciseId: maxes.entry.exerciseId,
                          exerciseName: entry.key,
                          formula: formula,
                          now: now,
                          keptAt: keeps[maxes.entry.exerciseId],
                        )
                            case final suggestion?)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: MaxSuggestionCard(
                              key: ValueKey('max_suggestion_${maxes.entry.exerciseId}'),
                              exerciseName: entry.key,
                              suggestion: suggestion,
                              unit: unit,
                              prKg: maxes.pr?.weightKg,
                              onUse: () => _useSuggestion(maxes.entry.exerciseId, entry.key, suggestion, unit),
                              onEnterOwn: () => showUpdateMaxSheet(
                                context,
                                exerciseId: maxes.entry.exerciseId,
                                exerciseName: entry.key,
                                from: maxes.entry,
                                pr: maxes.pr,
                              ),
                              onKeep: () => _keepOverSuggestion(maxes.entry.exerciseId, unit, suggestion),
                            ),
                          ),
                    ],
                  ],
                );
              },
            ),
          ),
        ],
    );
  }
}
