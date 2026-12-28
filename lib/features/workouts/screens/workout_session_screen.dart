import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/utils/duration_formatter.dart';
import '../../../shared/widgets/load_failure.dart';
import '../../../shared/widgets/responsive_layout.dart';
import '../../profile/providers/profile_provider.dart';
import '../../shell/widgets/breadcrumb_title.dart';
import '../providers/workout_detail_provider.dart';
import '../utils/session_times.dart';
import '../widgets/workout_summary.dart';

/// One finished session of a workout, opened from Workout history: when it
/// was done and how long it took, its notes, then every set as it was
/// recorded ([WorkoutSummary], read-only). Loads are the stored ones, never
/// re-resolved from today's 1RM. Repeating the workout is done from the
/// workout itself, one step back.
class WorkoutSessionScreen extends ConsumerWidget {
  const WorkoutSessionScreen({super.key, required this.workoutId});

  final String workoutId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(workoutDetailProvider(workoutId));
    final unit = ref.watch(unitPreferenceProvider);
    final workout = detail.asData?.value;

    return Scaffold(
      appBar: AppBar(title: BreadcrumbTitle(title: 'Workout history', current: workout?.title)),
      body: detail.whenLoaded(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => LoadFailureView(
          title: "Couldn't load this workout",
          retrying: detail.retrying,
          onRetry: () => ref.invalidate(workoutDetailProvider(workoutId)),
        ),
        data: (w) {
          final tokens = NomorexTokens.of(context);
          final when = w.finishedAt ?? w.startedAt;
          final notes = w.sessionNotes?.trim();
          return ListView(
            padding: contentPadding(context),
            children: [
              Text(w.title, style: Theme.of(context).textTheme.headlineMedium),
              const SizedBox(height: 4),
              Text(
                [
                  formatDate((when ?? w.date).toLocal()),
                  if ((w.startedAt, w.finishedAt) case (final start?, final finish?)) ...[
                    formatTimeRange(start, finish),
                    formatHoursMinutes(
                      SessionTimes(startedAt: start, finishedAt: finish, pausedSeconds: w.totalPausedSeconds).total,
                    ),
                  ],
                ].join(' · '),
                key: const Key('session_when'),
                style: tokens.bodySmall,
              ),
              if (notes != null && notes.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(notes, key: const Key('session_notes')),
              ],
              const SizedBox(height: 16),
              WorkoutSummary(workout: w, unit: unit, readOnly: true),
            ],
          );
        },
      ),
    );
  }
}
