import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../providers/my_prs_grouped_provider.dart';
import '../providers/personal_bests_provider.dart';
import '../../../shared/widgets/dashboard_empty_state_card.dart';
import '../../../shared/widgets/pr_card.dart';
import '../../../shared/widgets/responsive_layout.dart';
import '../utils/estimated_pr_label.dart';
import '../widgets/pr_progression.dart';
import '../../../core/constants/app_constants.dart';
import '../../training/widgets/training_add.dart';
import '../../training/widgets/training_search.dart';
import '../../../core/utils/weight_converter.dart';
import '../../../core/utils/date_formatter.dart';
import '../../profile/providers/profile_provider.dart';
import '../../../shared/widgets/load_failure.dart';

/// Training's PRs view: search and a card per lift. It has no app bar of its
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
                title: "Couldn't load your PRs",
                retrying: prsAsync.retrying,
                onRetry: () => ref.invalidate(personalBestsProvider),
              ),
              data: (_) {
                if (grouped.isEmpty) {
                  return ListView(
                    padding: shellListPadding(context),
                    children: [
                      DashboardEmptyStateCard(
                        ctaStyle: EmptyStateCtaStyle.link,
                        icon: Icons.emoji_events_outlined,
                        title: 'No PRs yet',
                        message: 'Log a personal best to start tracking your progress.',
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
                // A separate card per lift rather than one ListGroup: each
                // card carries a progression chart, and touching rows made
                // the charts hard to tell apart.
                return ListView(
                  padding: shellListPadding(context),
                  children: [
                    for (final entry in filtered.entries)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        // Each value list is sorted by date desc, so first =
                        // most recent.
                        child: PrCard(
                          exerciseName: entry.key,
                          weightDisplay: formatWeightForPreference(entry.value.first.weightKg, unit),
                          reps: entry.value.first.reps,
                          dateDisplay: formatDate(entry.value.first.date),
                          notes: entry.value.first.notes,
                          notesMaxLines: 2,
                          estimatedOneRepMaxDisplay:
                              estimatedOneRepMaxLabel(entry.value.first, formula, unit),
                          footer: PrProgression(
                            entries: entry.value,
                            formula: formula,
                            unitPreference: unit,
                          ),
                          onTap: () =>
                              context.push(AppConstants.routePrHistory(entry.value.first.exerciseId)),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
    );
  }
}
