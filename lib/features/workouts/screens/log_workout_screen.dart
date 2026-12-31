import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/load_failure.dart';
import '../../../shared/widgets/pinned_action.dart';
import '../../../shared/widgets/responsive_layout.dart';
import '../../ai/utils/suggest_exercises.dart';
import '../../exercises/models/exercise.dart';
import '../../exercises/widgets/exercise_picker_sheet.dart';
import '../../profile/providers/profile_provider.dart';
import '../../shell/widgets/breadcrumb_title.dart';
import '../models/workout.dart';
import '../models/workout_exercise.dart';
import '../providers/logged_workout_draft_provider.dart';
import '../providers/workout_detail_provider.dart';
import '../providers/workouts_provider.dart';
import '../widgets/exercise_editor_card.dart';
import '../widgets/set_editor.dart';
import 'save_logged_workout_screen.dart';

/// "Log a finished workout" (#268): the exercises and sets of a workout the
/// lifter already did, then Next to say when it was and save it.
///
/// Nothing is written until the first exercise is picked, which creates the
/// workout under the default name. From then on it's an ordinary workout that
/// hasn't been started, so leaving partway loses nothing: it stays in the
/// list, and a snackbar says so and offers Delete.
class LogWorkoutScreen extends ConsumerStatefulWidget {
  const LogWorkoutScreen({super.key});

  @override
  ConsumerState<LogWorkoutScreen> createState() => _LogWorkoutScreenState();
}

class _LogWorkoutScreenState extends ConsumerState<LogWorkoutScreen> with JustAddedExerciseHighlight {
  final _scroll = ScrollController();

  /// Null until the first exercise is picked.
  String? _workoutId;
  bool _saved = false;

  /// The `workout_exercises` row whose Add sets sheet should open.
  String? _addSetsFor;

  // Kept for [dispose], when neither ref nor context can be used.
  String _title = '';
  late ScaffoldMessengerState _messenger;
  late final WorkoutsNotifier _workouts = ref.read(workoutsProvider.notifier);

  @override
  void initState() {
    super.initState();
    _workouts;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _messenger = ScaffoldMessenger.of(context);
  }

  @override
  void dispose() {
    _scroll.dispose();
    // However the lifter left: back, the sidebar or a tab.
    if (_workoutId case final id? when !_saved) {
      final messenger = _messenger;
      final workouts = _workouts;
      final title = _title;
      WidgetsBinding.instance.addPostFrameCallback((_) => _sayWhereItWent(messenger, workouts, id, title));
    }
    super.dispose();
  }

  static void _sayWhereItWent(ScaffoldMessengerState messenger, WorkoutsNotifier workouts, String id, String title) {
    if (!messenger.mounted) return;
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        key: const Key('log_workout_left'),
        content: Text('$title is in your list, not finished yet'),
        persist: false,
        action: SnackBarAction(
          label: 'Delete',
          onPressed: () async {
            try {
              await workouts.deleteNotStarted(id);
            } catch (_) {
              if (!messenger.mounted) return;
              messenger.showSnackBar(SnackBar(content: Text("Couldn't delete $title. Try again from your list.")));
            }
          },
        ),
      ),
    );
  }

  Future<void> _addExercise() async {
    final id = _workoutId;
    final before = id == null
        ? const <WorkoutExercise>[]
        : (await ref.read(workoutDetailProvider(id).future)).exercises;
    if (!mounted) return;
    final beforeIds = {for (final e in before) e.id};
    final workout = id == null ? null : ref.read(workoutDetailProvider(id)).asData?.value;
    final added = await showExercisePickerSheet(
      context,
      addedExerciseIds: {for (final e in before) e.exerciseId},
      suggestFrom: workout == null
          ? null
          : ExerciseSuggestSource(
              noun: 'workout',
              outline: workoutExercisesOutline(workout, ref.read(unitPreferenceProvider)),
            ),
      onPick: _pick,
    );
    if (added == null || !mounted) return;
    final after = (await ref.read(workoutDetailProvider(_workoutId!).future)).exercises;
    final newRow = after.where((e) => !beforeIds.contains(e.id) && e.exerciseId == added.id).lastOrNull;
    if (newRow == null || !mounted) return;
    setState(() => _addSetsFor = newRow.id);
    highlightAddedExercise(newRow.id, scrollController: _scroll);
  }

  /// Saves the picked exercise, creating the workout for the first one. A
  /// failure shows in the picker, which stays open; a workout created before
  /// it is used by the next try.
  Future<void> _pick(Exercise exercise) async {
    var id = _workoutId;
    if (id == null) {
      var title = 'Workout';
      try {
        title = await ref.read(nextWorkoutNameProvider.future);
      } catch (_) {
        // A name is only a default: the save page can change it.
      }
      id = await _workouts.createWorkout(title: title);
      if (!mounted) return;
      setState(() {
        _workoutId = id;
        _title = title;
      });
    }
    await ref.read(workoutDetailProvider(id).notifier).addExercise(exercise.id);
  }

  /// Runs [change] on one exercise's sets, then moves the effort answer to the
  /// last of the sets it made: changing a group replaces its rows.
  Future<void> _changeSets(
    String exerciseId,
    Future<void> Function() change, {
    List<String> replaced = const [],
    double? effort,
  }) async {
    final provider = workoutDetailProvider(_workoutId!);
    final draft = ref.read(loggedWorkoutDraftProvider(_workoutId!).notifier);
    List<String> idsIn(Workout w) => [
      for (final e in w.exercises)
        if (e.id == exerciseId)
          for (final s in e.sets) s.id,
    ];
    final before = idsIn(await ref.read(provider.future)).toSet();
    await change();
    if (!mounted) return;
    final made = idsIn(await ref.read(provider.future)).where((id) => !before.contains(id));
    draft.setEffort(replaced: replaced, lastSetId: made.lastOrNull, rpe: effort);
  }

  Future<void> _next(Workout workout) async {
    if (workout.exercises.every((e) => e.sets.isEmpty)) {
      _messenger.hideCurrentSnackBar();
      _messenger.showSnackBar(const SnackBar(content: Text('Add the sets you did first')));
      return;
    }
    final result = await context.push<LoggedWorkoutResult>(AppConstants.routeWorkoutLogSave(workout.id));
    if (!mounted) return;
    switch (result) {
      case LoggedWorkoutSaved():
        _saved = true;
        context.go(AppConstants.routeWorkouts);
      case LoggedWorkoutEditExercise(:final workoutExerciseId):
        highlightAddedExercise(workoutExerciseId, scrollController: _scroll);
      case null:
    }
  }

  @override
  Widget build(BuildContext context) {
    final id = _workoutId;
    // Watched so the name is ready by the time an exercise is picked.
    if (id == null) ref.watch(nextWorkoutNameProvider);
    final detail = id == null ? null : ref.watch(workoutDetailProvider(id));
    final workout = detail?.asData?.value;

    return Scaffold(
      appBar: AppBar(title: const BreadcrumbTitle(title: 'Log a workout')),
      bottomNavigationBar: workout == null || workout.exercises.isEmpty
          ? null
          : PinnedAction(
              child: FilledButton(
                key: const Key('log_workout_next'),
                onPressed: () => _next(workout),
                child: const Text('Next'),
              ),
            ),
      body: detail == null
          ? _Empty(onAdd: _addExercise)
          : detail.whenLoaded(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, _) => LoadFailureView(
                title: "Couldn't load this workout",
                retrying: detail.retrying,
                onRetry: () => ref.invalidate(workoutDetailProvider(id!)),
              ),
              data: (workout) => workout.exercises.isEmpty ? _Empty(onAdd: _addExercise) : _editor(workout),
            ),
    );
  }

  Widget _editor(Workout workout) {
    final notifier = ref.read(workoutDetailProvider(workout.id).notifier);
    final efforts = ref.watch(loggedWorkoutDraftProvider(workout.id)).efforts;
    final unit = ref.watch(unitPreferenceProvider);
    return CustomScrollView(
      controller: _scroll,
      slivers: [
        SliverPadding(
          padding: contentPadding(context, bottom: 0),
          sliver: SliverReorderableList(
            itemCount: workout.exercises.length,
            itemBuilder: (context, i) {
              final ex = workout.exercises[i];
              return Padding(
                key: ValueKey(ex.id),
                padding: const EdgeInsets.only(bottom: 16),
                child: ExerciseEditorCard(
                  key: ex.id == highlightedExerciseId ? highlightKey : null,
                  index: i,
                  name: ex.exerciseName,
                  highlighted: ex.id == highlightedExerciseId,
                  onDelete: () => notifier.removeExercise(ex.id),
                  children: [
                    SetEditor(
                      sets: ex.sets.map((s) => s.toEditableRow()).toList(),
                      unit: unit,
                      exerciseDistanceUnit: ex.distanceUnit,
                      currentExerciseId: ex.exerciseId,
                      currentExerciseName: ex.exerciseName,
                      openAddSets: ex.id == _addSetsFor,
                      onAddSetsOpened: () => setState(() => _addSetsFor = null),
                      onAddPercentageSets: (sets) => _changeSets(
                        ex.id,
                        () => notifier.addPercentageSets(ex.id, sets),
                        effort: sets.last.lastSetRpe,
                      ),
                      onAddAbsoluteSets: (batch) => _changeSets(
                        ex.id,
                        () => notifier.addAbsoluteSets(ex.id, batch),
                        effort: batch.lastSetRpe,
                      ),
                      onReplaceGroup: notifier.replaceSetGroup,
                      logging: SetEditorLogging(
                        effortOf: (setId) => efforts[setId],
                        onReplaceGroup: (ids, count, prescription, effort) => _changeSets(
                          ex.id,
                          () => notifier.replaceSetGroup(ids, count, prescription),
                          replaced: ids,
                          effort: effort,
                        ),
                      ),
                      onReorderSets: (orderedIds) => notifier.reorderSets(ex.id, orderedIds),
                    ),
                  ],
                ),
              );
            },
            onReorderItem: (oldIndex, newIndex) {
              final ids = workout.exercises.map((e) => e.id).toList();
              final moved = ids.removeAt(oldIndex);
              ids.insert(newIndex, moved);
              notifier.reorderExercises(ids);
            },
          ),
        ),
        SliverPadding(
          padding: contentPadding(context, top: 0, bottom: 24),
          sliver: SliverToBoxAdapter(
            child: FilledButton.icon(
              key: const Key('log_workout_add_exercise'),
              style: NomorexTokens.of(context).secondaryButtonStyle,
              onPressed: _addExercise,
              icon: const Icon(Icons.add),
              label: const Text('Add exercise'),
            ),
          ),
        ),
      ],
    );
  }
}

/// Before the first exercise: what this is, and the one thing to do.
class _Empty extends StatelessWidget {
  const _Empty({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: contentPadding(context, top: 32),
      children: [
        Semantics(header: true, child: Text('What did you do?', style: theme.textTheme.titleLarge)),
        const SizedBox(height: 4),
        Text(
          "Add your exercises and sets. You'll set the time and name it at the end.",
          style: theme.textTheme.bodyMedium?.copyWith(color: NomorexTokens.of(context).palette.fg2),
        ),
        const SizedBox(height: 20),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            key: const Key('log_workout_add_exercise'),
            onPressed: onAdd,
            icon: const Icon(Icons.add),
            label: const Text('Add exercise'),
          ),
        ),
      ],
    );
  }
}
