import 'package:material_ui/material_ui.dart';
import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/distance_converter.dart';
import '../providers/workout_detail_provider.dart';
import '../widgets/live_set_row.dart';
import '../widgets/session_times_editor.dart';
import '../widgets/workout_summary.dart';
import '../models/workout.dart';
import '../models/workout_set.dart';
import '../providers/one_rep_max_provider.dart';
import '../utils/focus_sequence.dart';
import '../utils/session_times.dart';
import '../utils/set_result.dart';
import '../../profile/providers/profile_provider.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../shared/models/one_rep_max.dart';
import '../../../shared/widgets/load_failure.dart';
import '../../personal_bests/providers/max_suggestion_keeps_provider.dart';
import '../../personal_bests/widgets/finish_max_suggestions.dart';
import '../../personal_bests/providers/personal_bests_provider.dart';
import '../../personal_bests/models/personal_best.dart';
import '../../personal_bests/utils/current_max.dart';
import '../../personal_bests/utils/finish_milestones.dart';
import '../../personal_bests/widgets/finish_milestones.dart';
import '../../programs/utils/run_max_prompt.dart';
import '../../programs/widgets/run_max_prompt_sheet.dart';
import '../providers/finished_workouts_provider.dart';
import '../../../core/utils/one_rep_max_formula.dart';
import '../../../core/utils/weight_converter.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

// By the time this screen is reached, WorkoutDetailScreen has already paused
// the workout (via the Finish button), freezing the clock server-side — so
// the finish time shown here is that moment, regardless of how long the user
// spends writing notes before tapping Save. The lifter can correct it and the
// start (#254); corrected times are kept here and saved with the workout.
class FinishWorkoutScreen extends ConsumerStatefulWidget {
  const FinishWorkoutScreen({super.key, required this.workoutId});
  final String workoutId;

  @override
  ConsumerState<FinishWorkoutScreen> createState() => _FinishWorkoutScreenState();
}

class _FinishWorkoutScreenState extends ConsumerState<FinishWorkoutScreen> {
  final _notesController = TextEditingController();
  bool _initializedNotes = false;
  bool _busy = false;

  /// Times the lifter corrected; null while they're as recorded.
  DateTime? _startedAt;
  DateTime? _finishedAt;
  final _openedAt = DateTime.now();

  /// The last set logged before this screen opened. Read once, because
  /// correcting a set here logs it again, now.
  DateTime? _lastLogged;

  /// When the workout finished, in local time: as corrected, or when it was
  /// paused to come here.
  DateTime _finishOf(Workout workout) =>
      (_finishedAt ?? workout.pausedAt ?? workout.finishedAt ?? _openedAt).toLocal();

  /// Suggested maxes answered here, done once the workout is saved.
  List<FinishMaxAnswer> _maxAnswers = const [];

  /// Answers to the milestones' "use it as your current max?" (#249), by
  /// [FinishMilestone.key], and the sets the lifter said they didn't get.
  final _milestoneAnswers = <String, MilestoneAnswer>{};
  final _declinedSets = <String>{};

  /// Lifts whose current max was answered here, so the run prompt after Save
  /// doesn't ask about them again.
  final _answeredLifts = <String>{};

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  /// Saves the suggested maxes answered here (#234), after the workout:
  /// saved first, a new max would change the loads the save resolves this
  /// session's unlogged percentage sets from. Each answered lift is then
  /// marked answered, dated after the workout finished, so the Maxes view
  /// doesn't ask about the same sets again. The workout is already saved,
  /// so a failure here only says so.
  ///
  /// [milestones] go first (#249). A PR is saved whatever was answered: "Keep"
  /// and no answer only leave the current max alone.
  ///
  /// Everything is dated [finishedAt], so a PR from a workout finished for
  /// yesterday is yesterday's; a max the lifter chose counts from today.
  Future<void> _applyMaxAnswers(List<FinishMilestone> milestones, DateTime finishedAt) async {
    final covered = {for (final m in milestones) if (m.isPr || m.asksForMax) m.maxExerciseId};
    final messenger = ScaffoldMessenger.of(context);
    final notifier = ref.read(personalBestsProvider.notifier);
    final keeps = ref.read(maxSuggestionKeepsProvider.notifier);
    final unsaved = <String>[];

    for (final m in milestones) {
      final answer = m.asksForMax ? _milestoneAnswers[m.key] : null;
      if (answer != null) _answeredLifts.add(m.maxExerciseId);
      try {
        final use = answer is MilestoneUse;
        if (m.isPr || use) {
          await notifier.addPr(
            exerciseId: m.maxExerciseId,
            weightKg: m.weightKg,
            reps: m.reps,
            date: finishedAt,
            setsCurrentMax: use,
            currentMaxOn: use ? currentMaxOnFor(finishedAt) : null,
            sourceWorkoutSetId: m.setId,
          );
        }
        if (answer case MilestoneEntered(:final weightKg, :final reps)) {
          await notifier.addPr(
            exerciseId: m.maxExerciseId,
            weightKg: weightKg,
            reps: reps,
            date: finishedAt,
            currentMaxOn: currentMaxOnFor(finishedAt),
            kind: MaxKind.current,
          );
        }
        if (answer != null) await keeps.keep(m.maxExerciseId, DateTime.now());
      } catch (e, st) {
        await Sentry.captureException(e, stackTrace: st);
        unsaved.add(m.isPr ? '${m.exerciseName} PR' : '${m.exerciseName} max');
      }
    }
    for (final answer in _maxAnswers) {
      if (covered.contains(answer.exerciseId)) continue;
      _answeredLifts.add(answer.exerciseId);
      try {
        await answer.save?.call(notifier, finishedAt);
        await keeps.keep(answer.exerciseId, DateTime.now());
      } catch (e, st) {
        await Sentry.captureException(e, stackTrace: st);
        unsaved.add('new max');
      }
    }
    if (unsaved.isNotEmpty) {
      messenger.showSnackBar(
        SnackBar(content: Text("Workout saved, but your ${unsaved.join(', ')} wasn't. Add it from Maxes.")),
      );
    }
  }

  /// "Yes, I got it": logs the set as prescribed, which makes it a PR.
  Future<void> _logAsPrescribed(FinishMilestone m) async {
    try {
      await ref
          .read(workoutDetailProvider(widget.workoutId).notifier)
          .logSet(m.setId, reps: m.reps, rpe: null, weightKg: m.weightKg);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Couldn't save the log. Try again.")));
      }
    }
  }

  /// After a run session is saved (#235): asks, one lift at a time, whether
  /// to change a basis lift's current max for the rest of the program when
  /// its latest sessions in the run keep coming in hard (or easy). Lifts
  /// answered on this screen are left out. Never stops the screen from
  /// closing: anything that fails to load just asks nothing.
  Future<void> _askRunMaxes(DateTime finishedAt) async {
    final keepsNotifier = ref.read(maxSuggestionKeepsProvider.notifier);
    final notifier = ref.read(personalBestsProvider.notifier);
    final List<RunMaxPrompt> prompts;
    final String programName;
    final OneRepMaxFormula formula;
    try {
      final session = await ref.read(workoutDetailProvider(widget.workoutId).future);
      if (session.programInstanceId == null) return;
      final finished = await ref.read(finishedWorkoutsProvider.future);
      // The workout's own query doesn't name the program; the history's does.
      programName = session.programName ??
          finished.where((w) => w.programInstanceId == session.programInstanceId).firstOrNull?.programName ??
          'This program';
      formula = ref.read(oneRepMaxFormulaProvider);
      prompts = runMaxPrompts(
        session: session,
        finished: finished,
        entries: await ref.read(personalBestsProvider.future),
        formula: formula,
        now: DateTime.now(),
        keeps: await ref.read(maxSuggestionKeepsProvider.future),
        skip: _answeredLifts,
      );
    } catch (e, st) {
      await Sentry.captureException(e, stackTrace: st);
      return;
    }
    final unit = ref.read(unitPreferenceProvider);
    for (final prompt in prompts) {
      if (!mounted) return;
      final answer = await showRunMaxPrompt(
        context,
        prompt: prompt,
        programName: programName,
        unit: unit,
      );
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      try {
        final saved = switch (answer) {
          RunMaxUse(:final weightKg) => await notifier.acceptSuggestedMax(
              exerciseId: prompt.exerciseId,
              weightKg: weightKg,
              sourceWorkoutSetId: prompt.suggestion.sourceSetId,
              date: finishedAt,
            ),
          RunMaxEntered(:final weightKg, :final reps) => await notifier.addPr(
              exerciseId: prompt.exerciseId,
              weightKg: weightKg,
              reps: reps,
              date: finishedAt,
              currentMaxOn: currentMaxOnFor(finishedAt),
              kind: MaxKind.current,
            ),
          RunMaxKeep() => null,
        };
        await keepsNotifier.keep(prompt.exerciseId, DateTime.now());
        if (answer is RunMaxKeep) continue;
        final kg = switch (answer) {
          RunMaxUse(:final weightKg) => weightKg,
          RunMaxEntered(:final weightKg) => weightKg,
          RunMaxKeep() => 0.0,
        };
        messenger.showSnackBar(
          SnackBar(
            content: Text('${prompt.exerciseName} max set to ${formatWeightForPreference(kg, unit)} for the rest of $programName'),
            persist: false,
            action: saved == null ? null : SnackBarAction(label: 'Undo', onPressed: () => notifier.deletePr(saved)),
          ),
        );
      } catch (e, st) {
        await Sentry.captureException(e, stackTrace: st);
        messenger.showSnackBar(
          const SnackBar(content: Text("Workout saved, but your new max wasn't. Update it from Maxes.")),
        );
      }
    }
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      final notifier = ref.read(workoutDetailProvider(widget.workoutId).notifier);
      final notes = _notesController.text.trim();
      // Awaited rather than read off the screen's watch: the loads saved for
      // unlogged percentage sets must come from loaded 1RMs, never an empty
      // map that happened not to have loaded yet.
      final workout = await ref.read(workoutDetailProvider(widget.workoutId).future);
      final byId = await ref.read(oneRepMaxProvider.future);
      final byName = await ref.read(oneRepMaxByNameProvider.future);
      final finishedAt = _finishOf(workout);
      // Read before the save, against the maxes the lifter saw. Not knowing
      // them must never stop a workout from being saved.
      var milestones = const <FinishMilestone>[];
      try {
        milestones = finishMilestones(
          workout: workout,
          entries: await ref.read(personalBestsProvider.future),
          formula: ref.read(oneRepMaxFormulaProvider),
          byExerciseId: byId,
          byExerciseName: byName,
          declined: _declinedSets,
        );
      } catch (e, st) {
        await Sentry.captureException(e, stackTrace: st);
      }
      await notifier.finishWorkout(
        sessionNotes: notes.isEmpty ? null : notes,
        resolved: resolvedPercentageLoads(workout.exercises, byExerciseId: byId, byExerciseName: byName),
        startedAt: _startedAt,
        finishedAt: _finishedAt,
      );
      await _applyMaxAnswers(milestones, finishedAt);
      await _askRunMaxes(finishedAt);
      // pop, not go(routeWorkoutDetail(...)): this screen is always reached
      // by pushing on top of WorkoutDetailScreen, which go() would discard
      // from the stack — leaving the AppBar with no back button and no
      // shell nav (this route sits outside the shell), a dead end. Popping
      // reveals that same WorkoutDetailScreen, already showing "finished"
      // since finishWorkout() above already refreshed its provider.
      if (mounted) context.pop();
    } on PostgrestException catch (e) {
      // The server's own check of corrected times (finish_workout_session):
      // reachable when this device's clock is wrong.
      if (!e.message.startsWith('invalid_times:')) rethrow;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Those times can't be saved. Check the start and finish, then try again.")),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Opens the Log set sheet from a summary line, so a set can still be
  /// corrected, logged or skipped before the workout is saved.
  Future<void> _logFromSummary(WorkoutSet set, String label, double? prescribedKg, String unit) async {
    // Distances read in the unit the set was written in, else the exercise's, else the lifter's.
    final workout = ref.read(workoutDetailProvider(widget.workoutId)).asData?.value;
    final exercise = workout?.exercises.firstWhereOrNull((e) => e.id == set.workoutExerciseId);
    final result = await showLogSetSheet(
      context,
      set: set,
      unit: unit,
      setLabel: label,
      prescribedKg: prescribedKg,
      lastUsedKg: exercise == null ? null : lastUsedWeightKg(set, exercise, prescribedKg),
      distanceUnit: distanceUnitFor(exercise?.distanceUnit, ref.read(distanceUnitProvider), setUnit: set.distanceUnit),
    );
    if (result == null || !mounted) return;
    try {
      await applyLoggedSet(ref.read(workoutDetailProvider(widget.workoutId).notifier), set.id, result);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Couldn't save the log. Try again.")));
      }
    }
  }

  Future<void> _discard() async {
    // Buttons live in `content` (a Column), not `actions` (an OverflowBar):
    // OverflowBar dry-lays-out its children to measure their natural size,
    // and Expanded — needed here for the two buttons to fill the width
    // evenly — asserts when queried for an intrinsic size outside an actual
    // Flex layout pass. A Column gives the inner Row a normal bounded-width
    // layout instead, sidestepping that.
    final tokens = Theme.of(context).extension<NomorexTokens>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discard workout?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'This resets it back to not started. Sets you already logged or skipped stay as they are.',
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    style: tokens?.secondaryButtonStyle,
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    style: tokens?.dangerButtonStyle,
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Discard'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      final notifier = ref.read(workoutDetailProvider(widget.workoutId).notifier);
      await notifier.discardSession();
      if (mounted) context.go(AppConstants.routeWorkouts);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(workoutDetailProvider(widget.workoutId));
    final maxes = ref.watch(oneRepMaxProvider).asData?.value ?? const <String, OneRepMax>{};
    final maxesByName = ref.watch(oneRepMaxByNameProvider).asData?.value ?? const <String, OneRepMax>{};
    final unit = ref.watch(unitPreferenceProvider);
    final formula = ref.watch(oneRepMaxFormulaProvider);
    final entries = ref.watch(personalBestsProvider).asData?.value;
    final finished = ref.watch(finishedWorkoutsProvider).asData?.value;
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = Theme.of(context).extension<NomorexTokens>();

    return Scaffold(
      appBar: AppBar(title: const Text('Finish workout')),
      body: detail.whenLoaded(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => LoadFailureView(
          title: "Couldn't load this workout",
          retrying: detail.retrying,
          onRetry: () => ref.invalidate(workoutDetailProvider(widget.workoutId)),
        ),
        data: (workout) {
          if (!_initializedNotes) {
            _notesController.text = workout.sessionNotes ?? '';
            _initializedNotes = true;
            _lastLogged = lastLoggedAt(workout, before: workout.pausedAt ?? _openedAt);
          }
          final milestones = entries == null
              ? const <FinishMilestone>[]
              : finishMilestones(
                  workout: workout,
                  entries: entries,
                  formula: formula,
                  byExerciseId: maxes,
                  byExerciseName: maxesByName,
                  finished: finished,
                  declined: _declinedSets,
                );
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // startedAt is only null for a beat right after a
                      // successful Discard: discardSession() resets the
                      // workout to not-started, and this screen (still
                      // watching the provider) rebuilds with that cleared
                      // data before context.go() finishes navigating away.
                      if (workout.startedAt != null) ...[
                        Text(
                          '${workout.title} · ${formatDate(workout.date)}',
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                        const SizedBox(height: 4),
                        SessionTimesEditor(
                          times: SessionTimes(
                            startedAt: _startedAt ?? workout.startedAt!,
                            finishedAt: _finishOf(workout),
                            pausedSeconds: workout.totalPausedSeconds,
                          ),
                          lastLogged: _lastLogged,
                          onChanged: _busy
                              ? null
                              : ({startedAt, finishedAt}) => setState(() {
                                  _startedAt = startedAt ?? _startedAt;
                                  _finishedAt = finishedAt ?? _finishedAt;
                                }),
                        ),
                        const SizedBox(height: 20),
                      ],
                      WorkoutSummary(
                        badges: {
                          for (final m in milestones)
                            if (m.kind == MilestoneKind.pr)
                              m.setId: const SetBadge.pr()
                            else if (m.bestOfReps case final reps?)
                              m.setId: SetBadge.best(reps),
                        },
                        belowFacts: FinishMilestones(
                          milestones: milestones,
                          answers: _milestoneAnswers,
                          declined: {
                            for (final e in workout.exercises)
                              for (final (i, s) in e.sets.where((s) => s.setType.isWorking).indexed)
                                if (_declinedSets.contains(s.id) && !s.isDone && !s.isSkipped) s.id: '${e.exerciseName} set ${i + 1}',
                          },
                          formula: formula,
                          unit: unit,
                          onAnswer: (m, answer) => setState(() {
                            if (answer == null) {
                              _milestoneAnswers.remove(m.key);
                            } else {
                              _milestoneAnswers[m.key] = answer;
                            }
                          }),
                          onGotIt: _busy ? null : _logAsPrescribed,
                          onDecline: (setId, {required declined}) => setState(() {
                            declined ? _declinedSets.add(setId) : _declinedSets.remove(setId);
                          }),
                        ),
                        workout: workout,
                        unit: unit,
                        oneRepMaxes: maxes,
                        oneRepMaxesByName: maxesByName,
                        onLog: _busy ? null : (set, label, prescribedKg) => _logFromSummary(set, label, prescribedKg, unit),
                      ),
                      FinishMaxSuggestions(
                        workout: workout,
                        finishedAt: _finishOf(workout),
                        skip: {for (final m in milestones) if (m.isPr || m.asksForMax) m.exerciseId},
                        onAnswered: (answers) => _maxAnswers = answers,
                      ),
                      const SizedBox(height: 20),
                      TextField(
                        controller: _notesController,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: const InputDecoration(
                          labelText: 'Notes (optional)',
                          hintText: 'How did it go?',
                        ),
                        minLines: 3,
                        maxLines: 6,
                      ),
                      const SizedBox(height: 24),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton(
                              style: tokens?.dangerButtonStyle,
                              onPressed: _busy ? null : _discard,
                              child: const Text('Discard'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: FilledButton(
                              key: const Key('finish_save'),
                              onPressed: _busy ? null : _save,
                              child: const Text('Save'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

