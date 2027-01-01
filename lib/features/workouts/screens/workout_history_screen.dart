import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/utils/distance_converter.dart';
import '../../../core/utils/duration_formatter.dart';
import '../models/workout.dart';
import '../providers/finished_workouts_provider.dart';
import '../utils/workout_timer.dart';
import '../utils/session_maxes.dart';
import '../utils/set_result.dart';
import '../utils/set_target.dart';
import '../widgets/session_maxes.dart';
import '../../profile/providers/profile_provider.dart';
import '../../../core/utils/weight_converter.dart';
import '../../../shared/widgets/list_group.dart';
import '../../../shared/widgets/load_more_button.dart';
import '../../../shared/widgets/summary_card.dart';
import '../../../shared/widgets/responsive_layout.dart';
import '../../shell/widgets/breadcrumb_title.dart';
import '../../../shared/widgets/load_failure.dart';

class WorkoutHistoryScreen extends ConsumerStatefulWidget {
  const WorkoutHistoryScreen({super.key, this.initialGroupId});
  final String? initialGroupId;

  @override
  ConsumerState<WorkoutHistoryScreen> createState() => _WorkoutHistoryScreenState();
}

class _WorkoutHistoryScreenState extends ConsumerState<WorkoutHistoryScreen> {
  String? _filterGroupId;

  @override
  void initState() {
    super.initState();
    _filterGroupId = widget.initialGroupId;
  }

  @override
  Widget build(BuildContext context) {
    final historyAsync = ref.watch(workoutHistoryProvider(_filterGroupId));
    final unit = ref.watch(unitPreferenceProvider);

    return Scaffold(
      appBar: AppBar(title: const BreadcrumbTitle(title: 'Workout history')),
      body: historyAsync.whenLoaded(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => LoadFailureView(
          title: "Couldn't load your workout history",
          retrying: historyAsync.retrying,
          onRetry: () => ref.invalidate(workoutHistoryProvider(_filterGroupId)),
        ),
        data: (page) {
          final filterGroupId = _filterGroupId;
          final workouts = page.items;
          if (workouts.isEmpty && filterGroupId == null) {
            return const Center(child: Text("You haven't completed any workouts yet."));
          }

          return Column(
            children: [
              if (filterGroupId != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Filtering: ${workouts.isEmpty ? 'one workout' : workouts.first.title}',
                          style: Theme.of(context).textTheme.bodyMedium,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      TextButton(
                        onPressed: () => setState(() => _filterGroupId = null),
                        child: const Text('Clear filter'),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: workouts.isEmpty
                    ? const Center(child: Text('No completed sessions of this workout yet.'))
                    : ListView(
                        padding: shellListPadding(context),
                        children: [
                          ListGroup(
                            children: [
                              for (final workout in workouts)
                                _HistoryEntryTile(
                                  key: ValueKey('history_${workout.id}'),
                                  workout: workout,
                                  unit: unit,
                                  onTap: () => context.push(AppConstants.routeWorkoutSession(workout.id)),
                                ),
                            ],
                          ),
                          if (page.hasMore)
                            LoadMoreButton(
                              key: const Key('workout_history_load_more'),
                              onLoadMore: ref.read(workoutHistoryProvider(filterGroupId).notifier).loadMore,
                            ),
                        ],
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// One finished session: when, how long, sets done and skipped, and the
/// total load in the profile's unit, distance and calories when it has
/// them, with its notes when it has any and the current max each lift's
/// percentages came from. Opens the session's summary.
class _HistoryEntryTile extends ConsumerWidget {
  const _HistoryEntryTile({super.key, required this.workout, required this.unit, required this.onTap});

  final Workout workout;
  final String unit;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notes = workout.sessionNotes?.trim();
    final duration = formatDuration(computeElapsed(
      startedAt: workout.startedAt!,
      totalPausedSeconds: workout.totalPausedSeconds,
      finishedAt: workout.finishedAt,
    ));
    // Stored loads only: a finished session never re-resolves a percentage
    // from today's 1RM.
    final totals = workoutTotals(workout);
    final maxes = workoutSessionMaxes(workout);
    final hasNotes = notes != null && notes.isNotEmpty;

    return SummaryCard(
      icon: Icons.history,
      title: workout.title,
      body: !hasNotes && maxes.isEmpty
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (hasNotes) Text(notes, maxLines: 2, overflow: TextOverflow.ellipsis),
                if (hasNotes && maxes.isNotEmpty) const SizedBox(height: 8),
                if (maxes.isNotEmpty) SessionMaxList(maxes: maxes, unit: unit),
              ],
            ),
      chips: [
        SummaryInfoChip(Icons.event_outlined, formatDate(workout.finishedAt!.toLocal())),
        SummaryInfoChip(Icons.timer_outlined, duration),
        if (totals.total > 0) SummaryInfoChip(Icons.check, '${totals.done}/${totals.total} sets'),
        if (totals.skipped > 0) SummaryInfoChip(Icons.skip_next_outlined, '${totals.skipped} skipped'),
        if (totals.volumeKg > 0)
          SummaryInfoChip(Icons.fitness_center_outlined, formatTotalWeightForPreference(totals.volumeKg, unit)),
        if (totals.distanceM > 0)
          SummaryInfoChip(
            Icons.straighten,
            formatDistance(totals.distanceM, totals.distanceUnit ?? ref.watch(distanceUnitProvider)),
          ),
        if (totals.calories > 0) SummaryInfoChip(Icons.local_fire_department_outlined, formatCaloriesRange(totals.calories, null)),
      ],
      onTap: onTap,
    );
  }
}
