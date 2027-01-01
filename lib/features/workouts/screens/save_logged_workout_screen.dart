import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/utils/distance_converter.dart';
import '../../../core/utils/weight_converter.dart';
import '../../../shared/models/one_rep_max.dart';
import '../../../shared/widgets/list_group.dart';
import '../../../shared/widgets/load_failure.dart';
import '../../../shared/widgets/pinned_action.dart';
import '../../../shared/widgets/responsive_layout.dart';
import '../../ai/utils/suggest_text.dart';
import '../../ai/widgets/suggest_button.dart';
import '../../personal_bests/providers/personal_bests_provider.dart';
import '../../personal_bests/utils/finish_milestones.dart';
import '../../personal_bests/utils/save_finish_answers.dart';
import '../../personal_bests/widgets/finish_max_suggestions.dart';
import '../../personal_bests/widgets/finish_milestones.dart';
import '../../profile/providers/profile_provider.dart';
import '../../programs/utils/program_edit_summary.dart';
import '../../programs/widgets/ask_run_maxes.dart';
import '../../shell/widgets/breadcrumb_title.dart';
import '../models/workout.dart';
import '../models/workout_exercise.dart';
import '../models/workout_set.dart';
import '../providers/finished_workouts_provider.dart';
import '../providers/logged_workout_draft_provider.dart';
import '../providers/one_rep_max_provider.dart';
import '../providers/workout_detail_provider.dart';
import '../utils/focus_sequence.dart' show lastUsedWeightKg;
import '../utils/logged_time.dart';
import '../utils/logged_workout.dart';
import '../utils/set_result.dart';
import '../widgets/live_set_row.dart' show LogAction, LoggedSet, logUnit, showLogSetSheet;
import '../widgets/logged_time_editor.dart';
import '../widgets/set_editor.dart' show lastSetRpeLabel;
import '../widgets/workout_summary.dart' show SetBadge, SummaryFacts, WorkoutSummary;

/// What the save page hands back to the screen that opened it.
sealed class LoggedWorkoutResult {
  const LoggedWorkoutResult();
}

class LoggedWorkoutSaved extends LoggedWorkoutResult {
  const LoggedWorkoutSaved();
}

/// An exercise was tapped, to change its sets.
class LoggedWorkoutEditExercise extends LoggedWorkoutResult {
  const LoggedWorkoutEditExercise(this.workoutExerciseId);
  final String workoutExerciseId;
}

/// The last step of logging a finished workout (#268): when it was done, what
/// to call it and how it went, then Save, which writes it as finished in one
/// step. What's typed here lives in [loggedWorkoutDraftProvider], so going
/// back to change a set, or a save that fails, loses none of it.
///
/// With [planned] it's "I already did this" on a workout that was planned
/// (#269): its name is the heading, and in place of the name and description it
/// asks whether each set went as planned. Sets that didn't are kept in the
/// draft too, so going back leaves the workout as it was.
class SaveLoggedWorkoutScreen extends ConsumerStatefulWidget {
  const SaveLoggedWorkoutScreen({super.key, required this.workoutId, this.planned = false});

  final String workoutId;
  final bool planned;

  @override
  ConsumerState<SaveLoggedWorkoutScreen> createState() => _SaveLoggedWorkoutScreenState();
}

class _SaveLoggedWorkoutScreenState extends ConsumerState<SaveLoggedWorkoutScreen> {
  final _title = TextEditingController();
  final _notes = TextEditingController();
  final _sessionNotes = TextEditingController();
  bool _filled = false;
  bool _busy = false;
  String? _error;

  /// The workout and what it achieved as they were when Save was pressed,
  /// shown until this closes. Once saved, the workout belongs to history and
  /// its PRs are among the lifter's entries, so working either out again would
  /// compare the workout with itself.
  ({Workout workout, List<FinishMilestone> milestones})? _saving;

  /// The time until the lifter changes it: just now, for as long as usual.
  LoggedTime? _defaultTime;

  final _milestoneAnswers = <String, MilestoneAnswer>{};

  /// Planned sets that would be a PR and the lifter said they didn't get.
  final _declinedSets = <String>{};
  List<FinishMaxAnswer> _maxAnswers = const [];

  LoggedWorkoutDraftNotifier get _draft => ref.read(loggedWorkoutDraftProvider(widget.workoutId).notifier);

  /// The message shown once this page has gone. Shown while the pages are still
  /// changing, it would sit on both of them at once, which Flutter refuses to
  /// animate.
  SnackBar? _savedMessage;
  late ScaffoldMessengerState _messenger;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _messenger = ScaffoldMessenger.of(context);
  }

  @override
  void dispose() {
    if (_savedMessage case final message?) {
      final messenger = _messenger;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (messenger.mounted) messenger.showSnackBar(message);
      });
    }
    _title.dispose();
    _notes.dispose();
    _sessionNotes.dispose();
    super.dispose();
  }

  void _fill(Workout workout) {
    if (_filled) return;
    _filled = true;
    final draft = ref.read(loggedWorkoutDraftProvider(widget.workoutId));
    _title.text = draft.title ?? workout.title;
    _notes.text = draft.notes ?? workout.notes ?? '';
    _sessionNotes.text = draft.sessionNotes ?? '';
  }

  void _editExercise(WorkoutExercise exercise) => context.canPop()
      ? context.pop<LoggedWorkoutResult>(LoggedWorkoutEditExercise(exercise.id))
      : context.push(AppConstants.routeWorkoutEdit(widget.workoutId));

  /// [workout] with what the lifter has said about it: every set as typed, or,
  /// for a planned workout, only the sets that went differently.
  Workout _withResults(
    Workout workout,
    LoggedWorkoutDraft draft,
    DateTime finishedAt, {
    required Map<String, OneRepMax> byId,
    required Map<String, OneRepMax> byName,
  }) => widget.planned
      ? withLoggedSets(workout, draft.results, finishedAt: finishedAt)
      : asLoggedWorkout(
          workout,
          efforts: draft.efforts,
          finishedAt: finishedAt,
          byExerciseId: byId,
          byExerciseName: byName,
        );

  /// Opens the log sheet for a planned set. [workout] has the results so far.
  Future<void> _changeSet(Workout workout, WorkoutSet set, String label, double? prescribedKg, String unit) async {
    final exercise = workout.exercises.firstWhere((e) => e.id == set.workoutExerciseId);
    final result = await showLogSetSheet(
      context,
      set: set,
      unit: unit,
      setLabel: label,
      prescribedKg: prescribedKg,
      lastUsedKg: lastUsedWeightKg(set, exercise, prescribedKg),
      distanceUnit: distanceUnitFor(exercise.distanceUnit, ref.read(distanceUnitProvider), setUnit: set.distanceUnit),
    );
    if (result == null || !mounted) return;
    _setResult(set.id, result);
  }

  void _setResult(String setId, LoggedSet result) {
    final saved = ref.read(workoutDetailProvider(widget.workoutId)).asData?.value;
    final stored = saved?.exercises.expand((e) => e.sets).where((s) => s.id == setId).firstOrNull;
    // Cleared, and nothing was logged before this page: back to the plan.
    if (result.action == LogAction.clear && stored?.status == SetStatus.pending) {
      _draft.clearResult(setId);
    } else {
      _draft.setResult(setId, result);
    }
    if (_error != null) setState(() => _error = null);
  }

  Future<void> _save(LoggedTime time) async {
    if (time.isLate(DateTime.now())) {
      setState(() => _error = "It can't have finished later than now. Change the start time or the duration.");
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final id = widget.workoutId;
    var milestones = const <FinishMilestone>[];
    try {
      final workout = await ref.read(workoutDetailProvider(widget.workoutId).future);
      final draft = ref.read(loggedWorkoutDraftProvider(widget.workoutId));
      // Awaited, as on the Finish screen: a percentage set's load must come
      // from loaded 1RMs.
      final byId = await ref.read(oneRepMaxProvider.future);
      final byName = await ref.read(oneRepMaxByNameProvider.future);
      try {
        milestones = finishMilestones(
          workout: _withResults(workout, draft, time.finishedAt, byId: byId, byName: byName),
          entries: await ref.read(personalBestsProvider.future),
          formula: ref.read(oneRepMaxFormulaProvider),
          byExerciseId: byId,
          byExerciseName: byName,
          repBests: ref.read(repBestsProvider(widget.workoutId)).asData?.value,
          declined: _declinedSets,
        );
      } catch (e, st) {
        // Not knowing the PRs must never stop a workout from being saved.
        await Sentry.captureException(e, stackTrace: st);
      }
      if (!mounted) return;
      setState(() => _saving = (workout: workout, milestones: milestones));
      final sessionNotes = _sessionNotes.text.trim();
      await ref
          .read(workoutDetailProvider(widget.workoutId).notifier)
          .logFinishedWorkout(
            startedAt: time.startedAt,
            finishedAt: time.finishedAt,
            title: widget.planned ? null : _title.text.trim(),
            notes: widget.planned ? null : _notes.text.trim(),
            sessionNotes: sessionNotes.isEmpty ? null : sessionNotes,
            resolved: resolvedPercentageLoads(workout.exercises, byExerciseId: byId, byExerciseName: byName),
            planned: widget.planned,
            logged: [
              if (widget.planned)
                for (final r in draft.results.entries) r.value.toJson(r.key)
              else
                for (final e in workout.exercises)
                  for (final s in e.sets) {'set_id': s.id, 'rpe': ?draft.efforts[s.id]},
            ],
          );
    } catch (e, st) {
      final known = e is PostgrestException ? _refusal(e.message) : null;
      if (known == null) await Sentry.captureException(e, stackTrace: st);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _saving = null;
        _error = known ?? "Couldn't save the workout. Check your connection and try again.";
      });
      return;
    }
    if (!mounted) return;
    final answered = await saveFinishAnswers(
      ref,
      messenger,
      milestones: milestones,
      milestoneAnswers: _milestoneAnswers,
      maxAnswers: _maxAnswers,
      finishedAt: time.finishedAt,
    );
    if (!mounted) return;
    // A session of a program run asks about its maxes, as after Finish.
    if (widget.planned) {
      await askRunMaxes(
        context,
        ref,
        workoutId: id,
        finishedAt: time.finishedAt,
        answered: {...answered},
      );
      if (!mounted) return;
    }
    final day = loggedDayLabel(time.startedAt, DateTime.now());
    _savedMessage = SnackBar(
        key: const Key('logged_workout_saved'),
        content: Text(
          'Logged for ${daysAgo(time.startedAt, DateTime.now()) < 2 ? day.toLowerCase() : day}, '
          '${formatTime(time.startedAt)}',
        ),
        persist: false,
        // A planned workout goes back to its own page, which shows it.
        action: widget.planned ? null : SnackBarAction(
          label: 'View',
          onPressed: () {
            // Gone before the page changes: beside the sidebar every visited
            // tab shows it, and Flutter can't animate the same message twice.
            messenger.removeCurrentSnackBar();
            router.push(AppConstants.routeWorkoutSession(id));
          },
        ),
      );
    if (context.canPop()) {
      context.pop<LoggedWorkoutResult>(const LoggedWorkoutSaved());
    } else {
      context.go(widget.planned ? AppConstants.routeWorkoutDetail(id) : AppConstants.routeWorkouts);
    }
  }

  /// The server's own refusals (`log_finished_workout`) in the lifter's words.
  static String? _refusal(String message) => switch (message.split(':').first) {
    'invalid_times' => "Those times can't be saved. Check the date, start time and duration.",
    'already_started' => 'This workout has already been started or saved. Look for it in your list and history.',
    'archived' => 'This workout is archived. Restore it first.',
    'invalid_sets' => 'The sets changed since you opened this page. Go back, then try again.',
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(workoutDetailProvider(widget.workoutId));
    final usual = ref.watch(usualLengthProvider);
    return PopScope(
      // Leaving mid-save would drop the PRs saved after the workout.
      canPop: !_busy,
      child: switch (_saving) {
        final saving? => _page(saving.workout, usual),
        null => detail.whenLoaded(
          loading: _loading,
          error: (_, _) => Scaffold(
            appBar: _appBar,
            body: LoadFailureView(
              title: "Couldn't load this workout",
              retrying: detail.retrying,
              onRetry: () => ref.invalidate(workoutDetailProvider(widget.workoutId)),
            ),
          ),
          // The usual length only fills in the time, so failing to load it
          // stops nothing.
          data: (workout) =>
              usual.isLoading && !usual.hasValue && !usual.hasError ? _loading() : _page(workout, usual),
        ),
      },
    );
  }

  static final _appBar = AppBar(title: const BreadcrumbTitle(title: 'Save workout'));

  Widget _loading() => Scaffold(appBar: _appBar, body: const Center(child: CircularProgressIndicator()));

  Widget _page(Workout workout, AsyncValue<Duration?> usualAsync) {
    _fill(workout);
    final usual = usualAsync.asData?.value;
    final repBests = ref.watch(repBestsProvider(widget.workoutId)).asData?.value;
    final draft = ref.watch(loggedWorkoutDraftProvider(widget.workoutId));
    final time =
        draft.time ??
        (_defaultTime ??= LoggedTime.justNow(DateTime.now(), usual ?? kDefaultWorkoutLength));
    final byId = ref.watch(oneRepMaxProvider).asData?.value ?? const <String, OneRepMax>{};
    final byName = ref.watch(oneRepMaxByNameProvider).asData?.value ?? const <String, OneRepMax>{};
    final entries = ref.watch(personalBestsProvider).asData?.value;
    final formula = ref.watch(oneRepMaxFormulaProvider);
    final unit = ref.watch(unitPreferenceProvider);
    final logged = _withResults(workout, draft, time.finishedAt, byId: byId, byName: byName);
    final milestones = _saving?.milestones ??
        (entries == null
        ? const <FinishMilestone>[]
        : finishMilestones(
            workout: logged,
            entries: entries,
            formula: formula,
            byExerciseId: byId,
            byExerciseName: byName,
            repBests: repBests,
            declined: _declinedSets,
          ));

    final save = FilledButton(
      key: const Key('logged_save'),
      onPressed: _busy ? null : () => _save(time),
      child: _busy
          ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
          : const Text('Save workout'),
    );
    final error = _error == null
        ? null
        : Semantics(
            liveRegion: true,
            child: Text(
              _error!,
              key: const Key('logged_save_error'),
              style: NomorexTokens.of(context).bodySmall.copyWith(color: Theme.of(context).colorScheme.error),
            ),
          );

    // Answers are being saved while busy, so they can't change under it.
    final achieved = [
      for (final cards in [
      FinishMilestones(
        milestones: milestones,
        answers: _milestoneAnswers,
        declined: {
          for (final e in logged.exercises)
            for (final (i, s) in e.sets.where((s) => s.setType.isWorking).indexed)
              if (_declinedSets.contains(s.id) && !s.isDone && !s.isSkipped) s.id: '${e.exerciseName} set ${i + 1}',
        },
        formula: formula,
        unit: unit,
        onAnswer: (m, answer) => setState(() {
          answer == null ? _milestoneAnswers.remove(m.key) : _milestoneAnswers[m.key] = answer;
        }),
        // Only a planned set is asked about: any other was logged by the lifter.
        onGotIt: widget.planned
            ? (m) async => _setResult(m.setId, LoggedSet(reps: m.reps, rpe: null, weightKg: m.weightKg))
            : null,
        onDecline: (setId, {required declined}) => setState(() {
          declined ? _declinedSets.add(setId) : _declinedSets.remove(setId);
        }),
      ),
      FinishMaxSuggestions(
        workout: logged,
        finishedAt: time.finishedAt,
        skip: {for (final m in milestones) if (m.isPr || m.asksForMax) m.exerciseId},
        onAnswered: (answers) => _maxAnswers = answers,
      ),
      ]) IgnorePointer(ignoring: _busy, child: cards),
    ];
    final details = _details(workout, time, unit, hasHistory: usual != null);
    final notes = _sessionNotesField();
    final summary = widget.planned
        ? WorkoutSummary(
            workout: logged,
            unit: unit,
            asPlan: true,
            oneRepMaxes: byId,
            oneRepMaxesByName: byName,
            badges: {
              for (final m in milestones)
                if (m.kind == MilestoneKind.pr)
                  m.setId: const SetBadge.pr()
                else if (m.bestOfReps case final reps?)
                  m.setId: SetBadge.best(reps),
            },
            onLog: _busy ? null : (set, label, kg) => _changeSet(logged, set, label, kg, unit),
          )
        : _LoggedSummary(
            workout: logged,
            efforts: draft.efforts,
            unit: unit,
            onEdit: _busy ? null : _editExercise,
          );
    final summaryHeading = widget.planned
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text('Did it go as planned?', style: Theme.of(context).textTheme.titleMedium),
              ),
              const SizedBox(height: 4),
              Text('Tap any set that went differently.', style: NomorexTokens.of(context).bodySmall),
            ],
          )
        : const _Heading('What you did');
    final title = Text(workout.title, style: Theme.of(context).textTheme.headlineMedium);

    return LayoutBuilder(
      builder: (context, constraints) {
        // Side by side once each column has a phone's width.
        final wide = constraints.maxWidth >= 720;
        return Scaffold(
          appBar: _appBar,
          bottomNavigationBar: wide
              ? null
              : PinnedAction(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (error != null) ...[error, const SizedBox(height: 8)],
                      save,
                    ],
                  ),
                ),
          body: SingleChildScrollView(
            padding: contentPadding(context, bottom: 24),
            child: wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (widget.planned) ...[title, const SizedBox(height: 20)],
                            ...details,
                            const SizedBox(height: 16),
                            notes,
                          ],
                        ),
                      ),
                      const SizedBox(width: 40),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            summaryHeading,
                            summary,
                            ...achieved,
                            const SizedBox(height: 20),
                            if (error != null) ...[error, const SizedBox(height: 8)],
                            Align(alignment: Alignment.centerLeft, child: save),
                          ],
                        ),
                      ),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (widget.planned) ...[title, const SizedBox(height: 20)],
                      // What it achieved leads, since the button is pinned
                      // and a card at the end could be missed.
                      ...achieved,
                      if (milestones.isNotEmpty) const SizedBox(height: 20),
                      ...details,
                      if (!widget.planned) ...[const SizedBox(height: 16), notes],
                      const SizedBox(height: 20),
                      if (widget.planned) summaryHeading,
                      summary,
                      if (widget.planned) ...[const SizedBox(height: 8), notes],
                    ],
                  ),
          ),
        );
      },
    );
  }

  List<Widget> _details(Workout workout, LoggedTime time, String unit, {required bool hasHistory}) {
    Widget? suggest(SuggestField field, String noun, TextEditingController controller, ValueChanged<String> changed) =>
        workoutSuggestSuffix(field, workout, unit, noun: noun)(context, () => controller.text, (text) {
          controller.text = text;
          changed(text);
        });
    void titleChanged(String v) => _draft.setText(title: v);
    void notesChanged(String v) => _draft.setText(notes: v);
    return [
      const _Heading('When did you do it?'),
      LoggedTimeEditor(
        time: time,
        hasHistory: hasHistory,
        onChanged: _busy
            ? null
            : (t) {
                _draft.setTime(t);
                setState(() => _error = null);
              },
      ),
      if (!widget.planned) ...[
        const SizedBox(height: 24),
        TextField(
          key: const Key('logged_title'),
          controller: _title,
          enabled: !_busy,
          textCapitalization: TextCapitalization.sentences,
          onChanged: titleChanged,
          decoration: InputDecoration(
            labelText: 'Name',
            suffixIcon: suggest(SuggestField.title, 'name', _title, titleChanged),
            suffixIconConstraints: const BoxConstraints(),
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          key: const Key('logged_description'),
          controller: _notes,
          enabled: !_busy,
          textCapitalization: TextCapitalization.sentences,
          onChanged: notesChanged,
          minLines: 3,
          maxLines: 6,
          decoration: InputDecoration(
            labelText: 'Description',
            hintText: 'What this workout is about',
            helperText: 'Stays with the workout when you repeat it.',
            suffixIcon: suggest(SuggestField.description, 'description', _notes, notesChanged),
            suffixIconConstraints: const BoxConstraints(),
          ),
        ),
      ],
    ];
  }

  Widget _sessionNotesField() => TextField(
    key: const Key('logged_session_notes'),
    controller: _sessionNotes,
    enabled: !_busy,
    textCapitalization: TextCapitalization.sentences,
    onChanged: (v) => _draft.setText(sessionNotes: v),
    minLines: 2,
    maxLines: 6,
    decoration: const InputDecoration(labelText: 'Notes for this session', hintText: 'How did it go?'),
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Semantics(header: true, child: Text(text, style: Theme.of(context).textTheme.titleMedium)),
  );
}

/// What will be saved: the totals, then a line per exercise that goes back to
/// its sets.
class _LoggedSummary extends ConsumerWidget {
  const _LoggedSummary({required this.workout, required this.efforts, required this.unit, required this.onEdit});

  final Workout workout;
  final Map<String, double> efforts;
  final String unit;
  final ValueChanged<WorkoutExercise>? onEdit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = NomorexTokens.of(context);
    final theme = Theme.of(context);
    final distanceUnit = ref.watch(distanceUnitProvider);
    final totals = workoutTotals(workout);
    // As on the Finish screen: with "both", lbs first and kg under it.
    final volumeUnit = unit == 'both' ? 'lbs' : logUnit(unit);
    final exercises = workout.exercises.where((e) => e.sets.isNotEmpty).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SummaryFacts(
          cells: [
            ('${exercises.length}', exercises.length == 1 ? 'Exercise' : 'Exercises', null),
            ('${totals.total}', totals.total == 1 ? 'Set' : 'Sets', null),
            if (totals.volumeKg > 0)
              (
                formatTotalWeight(totals.volumeKg, volumeUnit).split(' ').first,
                '$volumeUnit lifted',
                unit == 'both' ? formatTotalWeight(totals.volumeKg, 'kg') : null,
              ),
          ],
        ),
        const SizedBox(height: 12),
        ListGroup(
          children: [
            for (final e in exercises)
              GroupableTile(
                key: ValueKey('logged_exercise_${e.id}'),
                onTap: onEdit == null ? null : () => onEdit!(e),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(e.exerciseName, style: theme.textTheme.titleSmall),
                          const SizedBox(height: 2),
                          Text(
                            [
                              setsLine(
                                e.exerciseName,
                                [for (final s in e.sets) s.toEditableRow()],
                                unit,
                                distanceUnit: distanceUnitFor(e.distanceUnit, distanceUnit),
                              ),
                              ?lastSetRpeLabel(efforts[e.sets.last.id]),
                            ].join(' · '),
                            style: theme.textTheme.bodyMedium?.copyWith(color: tokens.palette.fg2),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right, size: 20, color: tokens.palette.fg3),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}
