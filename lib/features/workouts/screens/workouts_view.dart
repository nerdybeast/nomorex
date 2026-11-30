import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../shared/widgets/archived_toggle.dart';
import '../../../shared/widgets/archived_row_actions.dart';
import '../../../shared/widgets/list_group.dart';
import '../../../shared/widgets/dashboard_empty_state_card.dart';
import '../../../shared/widgets/responsive_layout.dart';
import '../../../shared/widgets/copied_from_badge.dart';
import '../../../shared/widgets/summary_card.dart';
import '../../community/models/community_tab_request.dart';
import '../../training/widgets/training_add.dart';
import '../../training/widgets/training_search.dart';
import '../models/workout.dart';
import '../providers/workouts_provider.dart';
import '../utils/can_archive_workout.dart';
import '../utils/confirm_delete_workout_permanently.dart';
import '../../../shared/widgets/load_failure.dart';

/// Training's Workouts view: search, the Archived toggle and the list. It has
/// no app bar of its own; `TrainingScreen` supplies one, calling [refresh] and
/// [isRefreshing] for its Refresh action.
class WorkoutsView extends ConsumerStatefulWidget {
  const WorkoutsView({super.key});

  static bool isRefreshing(WidgetRef ref) =>
      ref.watch(workoutsProvider).isRefreshing || ref.watch(archivedWorkoutsProvider).isRefreshing;

  static void refresh(WidgetRef ref) {
    ref.read(workoutsProvider.notifier).refresh();
    ref.read(archivedWorkoutsProvider.notifier).refresh();
  }

  @override
  ConsumerState<WorkoutsView> createState() => _WorkoutsViewState();
}

class _WorkoutsViewState extends ConsumerState<WorkoutsView> {
  final _search = TextEditingController();
  String _searchQuery = '';
  bool _showArchived = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _clearSearch() {
    _search.clear();
    setState(() => _searchQuery = '');
  }

  @override
  Widget build(BuildContext context) {
    final activeAsync = ref.watch(workoutsProvider);
    final archivedAsync = ref.watch(archivedWorkoutsProvider);

    return Column(
      children: [
        Padding(
          padding: contentPadding(context, top: 12, bottom: 0),
          child: Row(
            children: [
              Expanded(
                child: TrainingSearchField(
                  keyPrefix: 'workouts',
                  controller: _search,
                  hint: _showArchived ? 'Search archived workouts…' : 'Search workouts…',
                  onChanged: (v) => setState(() => _searchQuery = v),
                ),
              ),
              // Nothing to switch to while nothing is archived; it comes back
              // with the first archived workout (and stays while it's on).
              if (archivedAsync.asData?.value.isNotEmpty == true || _showArchived) ...[
                const SizedBox(width: 8),
                ArchivedToggle(
                  key: const Key('archived_toggle'),
                  selected: _showArchived,
                  count: archivedAsync.asData?.value.length,
                  onChanged: (v) => setState(() => _showArchived = v),
                ),
              ],
              if (!_showArchived) ...[
                const SizedBox(width: 8),
                const TrainingAddControls(kind: TrainingAddKind.workout),
              ],
            ],
          ),
        ),
        Expanded(
          child: _showArchived
              ? _WorkoutList(key: const ValueKey('archived'), workoutsAsync: archivedAsync, archived: true, query: _searchQuery, onClearSearch: _clearSearch, onRetry: () => ref.invalidate(archivedWorkoutsProvider))
              : _WorkoutList(key: const ValueKey('active'), workoutsAsync: activeAsync, archived: false, query: _searchQuery, onClearSearch: _clearSearch, onRetry: () => ref.invalidate(workoutsProvider)),
        ),
      ],
    );
  }
}

class _WorkoutList extends StatelessWidget {
  const _WorkoutList({
    super.key,
    required this.workoutsAsync,
    required this.archived,
    required this.query,
    required this.onRetry,
    required this.onClearSearch,
  });

  /// Reloads whichever list this is, after a failed load.
  final VoidCallback onRetry;

  /// Empties the search field, from the no-results state.
  final VoidCallback onClearSearch;

  final AsyncValue<List<Workout>> workoutsAsync;
  final bool archived;
  final String query;

  @override
  Widget build(BuildContext context) {
    return workoutsAsync.whenLoaded(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, _) => LoadFailureView(
        title: archived ? "Couldn't load your archived workouts" : "Couldn't load your workouts",
        retrying: workoutsAsync.retrying,
        onRetry: onRetry,
      ),
      data: (workouts) {
        if (workouts.isEmpty) {
          return ListView(
            padding: shellListPadding(context),
            children: [
              DashboardEmptyStateCard(
                icon: archived ? Icons.archive_outlined : Icons.fitness_center_outlined,
                title: archived ? 'No archived workouts' : 'No workouts yet',
                message: archived
                    ? 'Workouts you archive show up here.'
                    : 'Create a workout to start logging your training.',
              ),
              if (!archived) ...[
                const SizedBox(height: 24),
                const TrainingStartOptions(kind: TrainingAddKind.workout),
              ],
            ],
          );
        }
        final filtered = query.isEmpty
            ? workouts
            : workouts.where((w) => w.title.toLowerCase().contains(query.toLowerCase())).toList();
        if (filtered.isEmpty) {
          return NoSearchResults(
            keyPrefix: 'workouts',
            message: archived ? 'No archived workouts match "$query".' : 'No workouts match "$query".',
            onClear: onClearSearch,
            community: archived ? null : CommunityTab.workouts,
          );
        }
        // Rows in one bordered container rather than a card each.
        return ListView(
          padding: shellListPadding(context),
          children: [
            ListGroup(
              children: [
                for (final w in filtered)
                  archived ? _ArchivedWorkoutTile(workout: w) : _WorkoutTile(workout: w),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _WorkoutTile extends ConsumerWidget {
  const _WorkoutTile({required this.workout});

  final Workout workout;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final w = workout;
    final names = w.exercises.map((e) => e.exerciseName).where((n) => n.isNotEmpty).toList();
    final text = names.isEmpty ? w.notes?.trim() : exercisePreview(names);
    final statusLabel = switch (w.status) {
      'in_progress' => 'In progress',
      'paused' => 'Paused',
      'finished' => 'Finished',
      _ => null,
    };
    return SummaryCard(
      icon: Icons.fitness_center_outlined,
      title: w.title,
      badge: w.isCopy
          ? CopiedFromBadge(
              isCopy: true,
              isImported: w.isImported,
              copiedFromUserId: w.copiedFromUserId,
              copiedFromDisplayName: w.copiedFromDisplayName,
              copiedFromSourceId: w.copiedFromSourceId,
            )
          : null,
      body: text == null || text.isEmpty
          ? null
          : Text(text, maxLines: 2, overflow: TextOverflow.ellipsis),
      status: statusLabel == null
          ? null
          : Text(
              statusLabel,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
      chips: [
        SummaryInfoChip(Icons.event_outlined, formatDate(w.date)),
        SummaryInfoChip(Icons.list_alt_outlined, pluralize(w.exercises.length, 'exercise')),
      ],
      onTap: () => context.push(AppConstants.routeWorkoutDetail(w.id)),
      trailing: PopupMenuButton<String>(
        onSelected: (value) async {
          final notifier = ref.read(workoutsProvider.notifier);
          if (value == 'duplicate') {
            await notifier.duplicateWorkout(w.id);
          } else if (value == 'edit') {
            if (context.mounted) context.push(AppConstants.routeWorkoutEdit(w.id));
          } else if (value == 'archive') {
            await notifier.archiveWorkout(w);
          }
        },
        itemBuilder: (_) => [
          const PopupMenuItem(value: 'edit', child: Text('Edit')),
          const PopupMenuItem(value: 'duplicate', child: Text('Duplicate')),
          // A live session has to be finished or discarded first.
          if (canArchiveWorkout(w)) const PopupMenuItem(value: 'archive', child: Text('Archive')),
        ],
      ),
    );
  }
}

class _ArchivedWorkoutTile extends ConsumerWidget {
  const _ArchivedWorkoutTile({required this.workout});

  final Workout workout;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final w = workout;
    return SummaryCard(
      archived: true,
      icon: Icons.fitness_center_outlined,
      title: w.title,
      chips: [
        SummaryInfoChip(
          Icons.archive_outlined,
          'Archived ${w.archivedAt != null ? formatDate(w.archivedAt!) : ''}'.trim(),
        ),
      ],
      onTap: () => context.push(AppConstants.routeWorkoutDetail(w.id)),
      trailing: ArchivedRowActions(
        onRestore: () => ref.read(workoutsProvider.notifier).restoreWorkout(w),
        onDelete: () => confirmAndDeleteWorkoutPermanently(context, ref, w),
      ),
    );
  }
}
