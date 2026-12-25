import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/distance_converter.dart';
import '../../../shared/models/one_rep_max.dart';
import '../../../shared/widgets/load_failure.dart';
import '../../../shared/widgets/responsive_layout.dart';
import '../../../shared/widgets/set_pr_link.dart';
import '../../../shared/widgets/summary_card.dart' show pluralize;
import '../../profile/providers/profile_provider.dart';
import '../models/workout.dart';
import '../models/workout_exercise.dart';
import '../models/workout_set.dart' show SetStatus;
import '../providers/one_rep_max_provider.dart';
import '../providers/workout_detail_provider.dart';
import '../utils/focus_sequence.dart';
import '../utils/focus_set_view.dart';
import '../utils/set_resolver.dart';
import '../widgets/elapsed_timer.dart';
import '../widgets/live_dot.dart';
import '../widgets/live_set_row.dart';
import '../widgets/exercise_max_row.dart';

/// The content column's width beside a wide window's margins.
const _kFocusMaxWidth = 560.0;

/// A started workout one set at a time: the set to do now, what comes next,
/// and one button that opens the log sheet, filled in with the prescription.
/// Saving there moves on. Reps, weight and effort are only ever entered in the
/// sheet, and switching exercises is done from the full workout screen, so the
/// space between the set and the Next card stays free.
///
/// It fills the screen at every width: its route sits outside the shell. It
/// opens at the first set not logged, and after the last one leads to the
/// Finish screen. A workout that isn't running or paused has nothing to focus
/// on, so it leaves for the workout's own screen.
class FocusWorkoutScreen extends ConsumerStatefulWidget {
  const FocusWorkoutScreen({super.key, required this.workoutId});

  final String workoutId;

  @override
  ConsumerState<FocusWorkoutScreen> createState() => _FocusWorkoutScreenState();
}

class _FocusWorkoutScreenState extends ConsumerState<FocusWorkoutScreen> {
  /// The set on screen, by id so a refetch can't move it.
  String? _setId;

  /// How many times the set on screen has changed; 0 means it's the one the
  /// screen opened on, which doesn't slide in.
  int _moves = 0;
  bool _busy = false;

  /// Why the last action failed, shown above the buttons until the next one.
  /// Not a snackbar: that floats over the very button to try again with.
  String? _failure;
  bool _leaving = false;

  WorkoutDetailNotifier get _notifier => ref.read(workoutDetailProvider(widget.workoutId).notifier);

  /// Back to the full workout screen, also when focus mode was opened from a
  /// link and there's nothing under it.
  void _exit() {
    final router = GoRouter.of(context);
    router.canPop() ? router.pop() : router.go(AppConstants.routeWorkoutDetail(widget.workoutId));
  }

  void _show(String setId) => setState(() {
        _setId = setId;
        _moves++;
        _failure = null;
      });

  /// Runs one save at a time, so a double tap can't log two sets. A failure
  /// says [failure] and stays put.
  Future<void> _run(String failure, Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failure = null;
    });
    try {
      await action();
    } catch (_) {
      if (mounted) setState(() => _failure = failure);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Saves [logged] on [sets]`[index]`, then goes to the next set, or to the
  /// Finish screen when it was the last.
  Future<void> _saveAndMoveOn(List<FocusSet> sets, int index, LoggedSet logged) async {
    // Worked out before saving: the refetch replaces the list.
    final next = nextPendingIndex(sets, index);
    var saved = false;
    await _run("Couldn't save the log. Try again.", () async {
      await applyLoggedSet(_notifier, sets[index].set.id, logged);
      saved = true;
    });
    if (!saved || !mounted) return;
    if (next == null) {
      await _finish();
    } else {
      _show(sets[next].set.id);
    }
  }

  /// Pauses and opens the Finish screen, as the workout screen's Finish does.
  /// It takes this screen's place, so saving or backing out of it lands on
  /// the workout.
  Future<void> _finish() => _run("Couldn't pause the workout. Try again.", () async {
        final workout = ref.read(workoutDetailProvider(widget.workoutId)).value;
        if (workout?.status == 'in_progress') await _notifier.pauseWorkout();
        if (!mounted) return;
        final router = GoRouter.of(context);
        final finish = AppConstants.routeWorkoutFinish(widget.workoutId);
        if (router.canPop()) {
          router.pushReplacement(finish);
        } else {
          router.go(AppConstants.routeWorkoutDetail(widget.workoutId));
          router.push(finish);
        }
      });

  Future<void> _togglePause(Workout workout) => workout.status == 'in_progress'
      ? _run("Couldn't pause the workout. Try again.", _notifier.pauseWorkout)
      : _run("Couldn't resume the workout. Try again.", _notifier.resumeWorkout);

  /// Opens the log sheet. Saving or skipping a set still to do moves on;
  /// editing one already logged, or closing the sheet, stays on it.
  Future<void> _openSheet(List<FocusSet> sets, int index, FocusSetView view, String unit, DistanceUnit distanceUnit) async {
    if (_busy) return;
    final f = sets[index];
    final result = await showLogSetSheet(
      context,
      set: f.set,
      unit: unit,
      setLabel: f.label.toLowerCase(),
      prescribedKg: view.prescribedKg,
      lastUsedKg: view.lastUsedKg,
      distanceUnit: distanceUnit,
      saveLabel: f.isHandled ? 'Save' : _logLabel(sets, index),
    );
    if (result == null || !mounted) return;
    if (f.isHandled) {
      await _run("Couldn't save the log. Try again.", () => applyLoggedSet(_notifier, f.set.id, result));
    } else {
      await _saveAndMoveOn(sets, index, result);
    }
  }

  static String _logLabel(List<FocusSet> sets, int index) =>
      nextPendingIndex(sets, index) == null ? 'Log and finish' : 'Log and next';

  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(workoutDetailProvider(widget.workoutId));
    final maxes = ref.watch(oneRepMaxProvider);
    final maxesByName = ref.watch(oneRepMaxByNameProvider);
    final workout = detail.value;
    final started = workout != null && (workout.status == 'in_progress' || workout.status == 'paused');

    return Scaffold(
      appBar: AppBar(
        // One screen with no list scrolling under it: no edge below the clock.
        shape: const Border(),
        centerTitle: true,
        leading: IconButton(
          key: const Key('focus_exit'),
          tooltip: 'Exit focus mode',
          icon: const Icon(Icons.close),
          onPressed: _exit,
        ),
        title: started ? _Clock(workout: workout) : null,
        actions: [
          if (started)
            IconButton(
              key: const Key('focus_pause_toggle'),
              tooltip: workout.status == 'in_progress' ? 'Pause workout' : 'Resume workout',
              icon: Icon(workout.status == 'in_progress' ? Icons.pause : Icons.play_arrow_outlined),
              onPressed: _busy ? null : () => _togglePause(workout),
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        child: detail.whenLoaded(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => LoadFailureView(
            title: "Couldn't load this workout",
            retrying: detail.retrying,
            onRetry: () => ref.invalidate(workoutDetailProvider(widget.workoutId)),
          ),
          data: (workout) {
            final sets = focusSets(workout);
            if (!started || sets.isEmpty) {
              if (!_leaving) {
                _leaving = true;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _exit();
                });
              }
              return const SizedBox.shrink();
            }
            // The log sheet starts from the load on screen, so wait for the
            // 1RMs rather than flash "No 1RM yet". If they can't load, carry on
            // without them, as the workout screen does.
            bool pending(AsyncValue<Object?> v) => !v.hasValue && !v.hasError;
            if (pending(maxes) || pending(maxesByName)) {
              return const Center(child: CircularProgressIndicator());
            }
            return _content(workout, sets, maxes.value ?? const {}, maxesByName.value ?? const {});
          },
        ),
      ),
    );
  }

  Widget _content(
    Workout workout,
    List<FocusSet> sets,
    Map<String, OneRepMax> byId,
    Map<String, OneRepMax> byName,
  ) {
    var index = _setId == null ? -1 : sets.indexWhere((f) => f.set.id == _setId);
    if (index < 0) {
      index = nextPendingIndex(sets, -1) ?? sets.length - 1;
      _setId = sets[index].set.id;
    }
    final f = sets[index];
    final unit = ref.watch(unitPreferenceProvider);
    final lifterDistance = ref.watch(distanceUnitProvider);
    DistanceUnit distanceOf(FocusSet f) =>
        distanceUnitFor(f.exercise.distanceUnit, lifterDistance, setUnit: f.set.distanceUnit);
    FocusSetView viewOf(FocusSet f) => FocusSetView.of(
          f,
          byExerciseId: byId,
          byExerciseName: byName,
          unit: unit,
          distanceUnit: distanceOf(f),
        );

    final view = viewOf(f);
    final nextIndex = nextPendingIndex(sets, index);
    final next = nextIndex == null ? null : sets[nextIndex];
    final nextIsNewExercise = next != null && next.exercise.id != f.exercise.id;
    void openSheet() => _openSheet(sets, index, view, unit, distanceOf(f));

    final VoidCallback primary;
    final String primaryLabel;
    if (f.isHandled) {
      primary = next == null ? _finish : () => _show(next.set.id);
      primaryLabel = next == null
          ? 'Finish workout'
          : (nextIsNewExercise ? 'Go to next exercise' : 'Back to ${next.label.toLowerCase()}');
    } else {
      // Not "Log and next": that's the sheet's button, the one that moves on.
      primary = openSheet;
      primaryLabel = 'Log set';
    }

    final wide = !isMobile(context);
    final tokens = NomorexTokens.of(context);
    final max = exerciseOneRepMax(f.exercise, set: f.set, byExerciseId: byId, byExerciseName: byName);
    Widget column(Widget child) => Center(
          heightFactor: 1,
          child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: _kFocusMaxWidth), child: child),
        );

    final nextCard = _NextCard(
      current: view,
      next: next,
      nextView: next == null ? null : viewOf(next),
      isNewExercise: nextIsNewExercise,
      allLogged: next == null && f.isHandled,
      unit: unit,
    );
    // Large text, or a phone on its side: the Next card scrolls with the set,
    // so only the buttons have to fit.
    final cramped = _hasLargeText(context) || MediaQuery.sizeOf(context).height < 520;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        column(_Progress(workout: workout, current: f.exercise, handled: sets.where((s) => s.isHandled).length)),
        // On a phone the buttons stay at the bottom, under the thumb; with a
        // whole window to fill they follow the set instead.
        Flexible(
          fit: wide ? FlexFit.loose : FlexFit.tight,
          child: _SlideIn(
            key: ValueKey('focus_set_${f.set.id}'),
            animate: _moves > 0,
            child: SingleChildScrollView(
              padding: EdgeInsets.only(top: wide ? 48 : 20, bottom: 16),
              child: column(
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _ExerciseHeader(exercise: f.exercise, oneRepMax: max, unit: unit),
                      const SizedBox(height: 28),
                      _SetHeading(set: f, isLast: isLastSet(sets, index)),
                      const SizedBox(height: 4),
                      _SetNumbers(current: f, onSelect: _busy ? null : _show),
                      const SizedBox(height: 16),
                      _SetHero(set: f, view: view),
                      if (cramped) ...[const SizedBox(height: 20), nextCard],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        column(
          Padding(
            padding: EdgeInsets.fromLTRB(20, wide ? 16 : 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!cramped) ...[nextCard, const SizedBox(height: 12)],
                if (_failure case final failure?) ...[
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      failure,
                      key: const Key('focus_failure'),
                      style: tokens.bodySmall.copyWith(color: Theme.of(context).colorScheme.error),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        key: Key(f.isHandled ? 'focus_edit' : 'focus_skip'),
                        style: _big(tokens.secondaryButtonStyle),
                        onPressed: _busy
                            ? null
                            : (f.isHandled ? openSheet : () => _saveAndMoveOn(sets, index, const LoggedSet.skip())),
                        child: Text(f.isHandled ? 'Edit log' : 'Skip set'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: FilledButton(
                        key: const Key('focus_primary'),
                        style: _big(const ButtonStyle()),
                        onPressed: _busy ? null : primary,
                        child: Text(primaryLabel, textAlign: TextAlign.center),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Taller than a page's buttons: tapped between sets, often without looking.
  static ButtonStyle _big(ButtonStyle style) => style.copyWith(
        minimumSize: const WidgetStatePropertyAll(Size.fromHeight(52)),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 8)),
      );
}

/// Text set at 1.3× or more, where side-by-side text stops fitting a phone.
bool _hasLargeText(BuildContext context) => MediaQuery.textScalerOf(context).scale(10) > 13;

/// The workout clock in the app bar: a status dot, the time, and "Paused".
class _Clock extends StatelessWidget {
  const _Clock({required this.workout});

  final Workout workout;

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    final isLive = workout.status == 'in_progress';
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          LiveDot(isLive: isLive),
          const SizedBox(width: 10),
          ElapsedTimer(
            startedAt: workout.startedAt!,
            totalPausedSeconds: workout.totalPausedSeconds,
            pausedAt: workout.pausedAt,
            style: tokens.stepperValue.copyWith(color: isLive ? null : tokens.fg3),
          ),
          if (!isLive) ...[
            const SizedBox(width: 10),
            Text('Paused', style: tokens.bodySmall),
          ],
        ],
      ),
    );
  }
}

/// One piece per exercise, as wide as its share of the sets, filled as its
/// sets are logged or skipped. The current exercise fills in the accent.
class _Progress extends StatelessWidget {
  const _Progress({required this.workout, required this.current, required this.handled});

  final Workout workout;
  final WorkoutExercise current;
  final int handled;

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    final p = tokens.palette;
    final segments = focusSegments(workout);
    final total = segments.fold(0, (n, s) => n + s.total);
    final at = segments.indexWhere((s) => s.exerciseId == current.id);
    final exerciseText = 'Exercise ${at + 1} of ${segments.length}';
    final setsText = '$handled of ${pluralize(total, 'set')}';
    final still = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      container: true,
      label: 'Workout progress',
      value: '$exerciseText, $setsText',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                for (final (i, s) in segments.indexed) ...[
                  if (i > 0) SizedBox(width: segments.length > 12 ? 2 : 4),
                  Expanded(
                    flex: s.total,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: ColoredBox(
                        color: p.borderDefault,
                        child: SizedBox(
                          height: 6,
                          child: AnimatedFractionallySizedBox(
                            duration: still ? Duration.zero : const Duration(milliseconds: 250),
                            curve: Curves.easeOutCubic,
                            alignment: Alignment.centerLeft,
                            widthFactor: s.handled / s.total,
                            child: ColoredBox(color: i == at ? p.primary : p.fg2),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 12,
              children: [
                Text(exerciseText, style: tokens.bodySmall),
                Text(setsText, key: const Key('focus_sets_done'), style: tokens.bodySmall),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The exercise's name, description and the lifter's 1RM. It keeps the same
/// height without a 1RM, so the set below doesn't jump between exercises.
class _ExerciseHeader extends StatelessWidget {
  const _ExerciseHeader({required this.exercise, required this.oneRepMax, required this.unit});

  final WorkoutExercise exercise;
  final ExerciseOneRepMax? oneRepMax;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final p = NomorexTokens.of(context).palette;
    final notes = exercise.notes;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 118),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(exercise.exerciseName, style: Theme.of(context).textTheme.headlineMedium),
          ),
          if (notes != null && notes.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(notes, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: p.fg2)),
          ],
          if (oneRepMax case final max?) ...[
            const SizedBox(height: 16),
            DecoratedBox(
              decoration: BoxDecoration(
                color: p.bg1,
                border: Border.all(color: p.borderDefault),
                borderRadius: BorderRadius.circular(NomorexSizes.radiusLg),
              ),
              child: ExerciseMaxRow(key: const Key('focus_one_rep_max'), oneRepMax: max, unit: unit),
            ),
          ],
        ],
      ),
    );
  }
}

/// "Set 4 of 6", with "Last set" in the accent on the exercise's last one,
/// the moment to push. Announced when it changes, since moving on replaces
/// the screen under a screen reader's cursor.
class _SetHeading extends StatelessWidget {
  const _SetHeading({required this.set, required this.isLast});

  final FocusSet set;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.titleLarge;
    return MergeSemantics(
      child: Semantics(
        header: true,
        liveRegion: true,
        child: Wrap(
          spacing: 10,
          children: [
            Text(set.heading, key: const Key('focus_set_heading'), style: style),
            if (isLast) Text('Last set', style: style?.copyWith(color: NomorexTokens.of(context).primaryText)),
          ],
        ),
      ),
    );
  }
}

/// The exercise's sets by number, to look back at a logged one or jump ahead.
/// A gap separates warm-ups, working sets and cool-downs, which are each
/// numbered from 1.
class _SetNumbers extends StatelessWidget {
  const _SetNumbers({required this.current, required this.onSelect});

  final FocusSet current;
  final ValueChanged<String>? onSelect;

  @override
  Widget build(BuildContext context) {
    final sets = [for (final s in current.exercise.sets) FocusSet(exercise: current.exercise, set: s)];
    return Transform.translate(
      // The numbers' own circles line up with the text, not their tap areas.
      offset: const Offset(-6, 0),
      child: Wrap(
        children: [
          for (final (i, f) in sets.indexed)
            Padding(
              padding: EdgeInsets.only(left: i > 0 && sets[i - 1].set.setType != f.set.setType ? 12 : 0),
              child: _number(f),
            ),
        ],
      ),
    );
  }

  Widget _number(FocusSet f) {
    final isCurrent = f.set.id == current.set.id;
    final state = switch (f.set.status) {
      SetStatus.done => ', done',
      SetStatus.skipped => ', skipped',
      SetStatus.pending => '',
    };
    final onTap = onSelect == null || isCurrent ? null : () => onSelect!(f.set.id);
    return Semantics(
      container: true,
      button: true,
      selected: isCurrent,
      label: '${f.label}$state',
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('focus_number_${f.set.id}'),
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: SizedBox.square(
          dimension: 44,
          child: Center(
            child: SetNumberBadge(
              number: f.number,
              status: f.set.status,
              dimension: 32,
              showCheck: true,
              current: isCurrent,
            ),
          ),
        ),
      ),
    );
  }
}

/// The set itself, large enough to read from the bar: "3 × 108 lbs", then the
/// load in the other unit and the prescription it came from. It shrinks to fit
/// rather than wrapping.
class _SetHero extends StatelessWidget {
  const _SetHero({required this.set, required this.view});

  final FocusSet set;
  final FocusSetView view;

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    final p = tokens.palette;
    final wide = !isMobile(context);
    final repsStyle = wide ? tokens.focusRepsWide : tokens.focusReps;
    final loadStyle = wide ? tokens.focusLoadWide : tokens.focusLoad;
    final color = focusLoadColor(view.tone, p);
    final detail = [if (view.missingOneRepMax) 'No 1RM yet', ...view.details].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: view.target, style: repsStyle),
                if (view.load case final load?) ...[
                  TextSpan(text: ' ', style: repsStyle),
                  TextSpan(
                    text: load,
                    style: view.tone == FocusLoadTone.missing
                        ? Theme.of(context).textTheme.displaySmall?.copyWith(color: color)
                        : loadStyle.copyWith(color: color),
                  ),
                ],
              ],
            ),
            key: const Key('focus_set_main'),
            maxLines: 1,
          ),
        ),
        const SizedBox(height: 2),
        Wrap(
          spacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (view.otherUnitLoad case final other?) Text(other, style: tokens.weightLg.copyWith(color: color)),
            if (detail.isNotEmpty)
              Text(
                detail,
                key: const Key('focus_set_detail'),
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: p.fg2),
              ),
            if (view.missingOneRepMax)
              SetPrLink(
                exerciseId: resolveBasisExerciseId(set.set, set.exercise),
                exerciseName: set.set.basisExerciseName ?? set.exercise.exerciseName,
                label: set.set.basisExerciseId == null ? 'Set PR' : 'Set ${set.set.basisExerciseName} PR',
                style: Theme.of(context).textTheme.titleSmall,
              ),
          ],
        ),
      ],
    );
  }
}

Color focusLoadColor(FocusLoadTone tone, NomorexPalette p) => switch (tone) {
      FocusLoadTone.resolved => p.info,
      FocusLoadTone.plain => p.fg1,
      FocusLoadTone.missing => p.fg3,
    };

/// What comes after this set. The next set of the same exercise says how the
/// weight changes; a new exercise takes the accent and leads with its name,
/// so the lifter knows this one is over.
class _NextCard extends StatelessWidget {
  const _NextCard({
    required this.current,
    required this.next,
    required this.nextView,
    required this.isNewExercise,
    required this.allLogged,
    required this.unit,
  });

  final FocusSetView current;

  /// Null after the last set.
  final FocusSet? next;
  final FocusSetView? nextView;
  final bool isNewExercise;

  /// Looking back with nothing left to log.
  final bool allLogged;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    final p = tokens.palette;
    final text = Theme.of(context).textTheme;
    final next = this.next;
    final view = nextView;

    final String head;
    String? trailing;
    if (next == null || view == null) {
      head = allLogged ? 'Every set is logged' : 'Next';
    } else if (isNewExercise) {
      head = 'Next exercise';
      trailing = pluralize(next.exercise.sets.where((s) => s.status == SetStatus.pending).length, 'set');
    } else {
      head = 'Next: ${next.heading.toLowerCase()}';
      final from = current.weightKg;
      final to = view.weightKg;
      if (from != null && to != null) trailing = weightStep(from, to, unit);
    }
    // Large text leaves no room beside the set, so the change goes under it.
    final stacked = _hasLargeText(context);
    final changed = !isNewExercise && trailing != null && trailing != 'Same weight';

    final trailingText = trailing == null
        ? null
        : Text(
            trailing,
            key: const Key('focus_next_change'),
            style: changed ? tokens.buttonSmall.copyWith(color: p.fg1) : tokens.bodySmall,
          );

    return MergeSemantics(
      child: Container(
        key: const Key('focus_next'),
        constraints: const BoxConstraints(minHeight: 64),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: isNewExercise ? Color.alphaBlend(p.primarySubtle, p.bg0) : p.bg1,
          border: Border.all(color: isNewExercise ? p.primaryBorder : p.borderSubtle),
          borderRadius: BorderRadius.circular(NomorexSizes.radiusLg),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(head, style: tokens.bodySmall),
                  if (isNewExercise)
                    Text(next!.exercise.exerciseName, maxLines: 2, overflow: TextOverflow.ellipsis, style: text.titleMedium),
                  if (view == null)
                    Text('Finish the workout', style: text.titleSmall)
                  else
                    Text.rich(
                      TextSpan(
                        style: text.titleSmall,
                        children: [
                          TextSpan(text: view.target),
                          if (view.load case final load?)
                            TextSpan(
                              text: ' ${[load, ?view.otherUnitLoad].join(' / ')}',
                              style: view.tone == FocusLoadTone.missing
                                  ? TextStyle(color: p.fg3)
                                  : tokens.weight.copyWith(color: focusLoadColor(view.tone, p)),
                            ),
                        ],
                      ),
                    ),
                  if (stacked) ?trailingText,
                ],
              ),
            ),
            if (!stacked && trailingText != null) ...[const SizedBox(width: 12), trailingText],
          ],
        ),
      ),
    );
  }
}

/// Slides a new set in from the right, once, unless the device asks for less
/// motion.
class _SlideIn extends StatelessWidget {
  const _SlideIn({super.key, required this.animate, required this.child});

  final bool animate;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!animate || MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      builder: (_, t, child) => Opacity(
        opacity: 0.35 + 0.65 * t,
        child: Transform.translate(offset: Offset(24 * (1 - t), 0), child: child),
      ),
      child: child,
    );
  }
}
