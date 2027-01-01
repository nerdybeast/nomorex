import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/utils/exercise_name.dart';
import '../../../core/utils/weight_converter.dart';
import '../../../shared/widgets/list_group.dart';
import '../../../shared/widgets/responsive_layout.dart';
import '../../exercises/providers/exercises_provider.dart';
import '../../personal_bests/providers/personal_bests_provider.dart';
import '../../personal_bests/utils/current_max.dart';
import '../../personal_bests/widgets/update_max_sheet.dart';
import '../../personal_bests/providers/max_suggestion_keeps_provider.dart';
import '../../personal_bests/utils/max_evidence.dart';
import '../../personal_bests/widgets/max_suggestion_card.dart';
import '../../workouts/models/workout.dart';
import '../../workouts/providers/finished_workouts_provider.dart';
import '../../profile/providers/profile_provider.dart';
import '../../workouts/providers/one_rep_max_provider.dart';
import '../models/program.dart';
import '../utils/max_check_in.dart';

/// The program-start check-in (#232): before a run is laid out, asks about
/// each basis lift of [program]'s percentage sets that has no max or a stale
/// one, and saves the answers as current maxes. Returns true to go ahead and
/// start, false when the lifter backed out.
///
/// When nothing needs asking (no percentage sets, or every basis lift is up
/// to date) it shows nothing and returns true, and so does a failure to load
/// the lifter's maxes: the check-in must never be what stops a program from
/// starting.
///
/// A lift whose recent logged sets point away from its current max (#234)
/// is asked about with that suggestion instead, even when the max isn't
/// stale. A failure to load the history only leaves suggestions out.
///
/// [foreign] is a program the lifter doesn't own (starting a Community
/// program): its lifts are matched by name, and a max for a lift the lifter
/// has no exercise for creates that exercise by name, as the copy will.
Future<bool> runMaxCheckIn(
  BuildContext context,
  WidgetRef ref, {
  required Program program,
  required DateTime startDate,
  bool foreign = false,
}) async {
  final lifts = programBasisLifts(program);
  if (lifts.isEmpty) return true;

  final MaxCheckIn checkIn;
  try {
    final entries = await ref.read(personalBestsProvider.future);
    final byName = await ref.read(oneRepMaxByNameProvider.future);
    final formula = ref.read(oneRepMaxFormulaProvider);
    final now = DateTime.now();
    List<Workout> workouts;
    Map<String, DateTime> keeps;
    try {
      workouts = await ref.read(maxEvidenceWorkoutsProvider.future);
      keeps = await ref.read(maxSuggestionKeepsProvider.future);
    } catch (e, st) {
      await Sentry.captureException(e, stackTrace: st);
      workouts = const [];
      keeps = const {};
    }
    checkIn = maxCheckIn(
      lifts: lifts,
      entries: entries,
      formula: formula,
      now: now,
      hasMaxByName: (name) => byName.containsKey(normalizeExerciseName(name)),
      suggestionFor: (lift, maxes) => liftSuggestion(
        maxes: maxes,
        workouts: workouts,
        exerciseId: maxes.entry.exerciseId,
        exerciseName: maxes.entry.exerciseName,
        formula: formula,
        now: now,
        keptAt: keeps[maxes.entry.exerciseId],
      ),
    );
  } catch (e, st) {
    await Sentry.captureException(e, stackTrace: st);
    return true;
  }
  if (checkIn.isEmpty || !context.mounted) return true;

  final body = MaxCheckInBody(
    programName: program.name,
    startDate: startDate,
    checkIn: checkIn,
    foreign: foreign,
  );
  final go = isMobile(context)
      ? await showModalBottomSheet<bool>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          showDragHandle: true,
          builder: (_) => body,
        )
      : await showDialog<bool>(
          context: context,
          builder: (_) => Dialog(
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 520), child: body),
          ),
        );
  return go ?? false;
}

/// The check-in's content: one row per lift, then Start. Answers are kept
/// here and saved only on Start, so backing out saves nothing.
class MaxCheckInBody extends ConsumerStatefulWidget {
  const MaxCheckInBody({
    super.key,
    required this.programName,
    required this.startDate,
    required this.checkIn,
    this.foreign = false,
  });

  final String programName;
  final DateTime startDate;
  final MaxCheckIn checkIn;
  final bool foreign;

  @override
  ConsumerState<MaxCheckInBody> createState() => _MaxCheckInBodyState();
}

class _MaxCheckInBodyState extends ConsumerState<MaxCheckInBody> {
  final _answers = <String, MaxAnswer>{};
  bool _saving = false;
  String? _error;

  List<MaxCheckItem> get _items => widget.checkIn.items;

  Future<void> _start() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final notifier = ref.read(personalBestsProvider.notifier);
      for (final item in _items) {
        final answer = _answers[item.lift.id];
        if (answer == null) continue;
        if (item.suggestion != null && answer is MaxKeep) {
          await ref.read(maxSuggestionKeepsProvider.notifier).keep(item.maxes!.entry.exerciseId, DateTime.now());
        }
        if (answer is MaxUseSuggested) {
          await notifier.acceptSuggestedMax(
            exerciseId: item.maxes!.entry.exerciseId,
            weightKg: answer.weightKg,
            sourceWorkoutSetId: answer.sourceSetId,
          );
          _answers.remove(item.lift.id);
          continue;
        }
        final save = maxToSave(item, answer);
        if (save == null) continue;
        final exerciseId = item.maxes?.entry.exerciseId ??
            (widget.foreign
                ? (await ref.read(exercisesProvider.notifier).ensureExerciseByName(item.lift.name)).id
                : item.lift.id);
        await notifier.addPr(
          exerciseId: exerciseId,
          weightKg: save.weightKg,
          reps: save.reps,
          date: DateTime.now(),
          kind: maxKindToSave(item, answer),
        );
        // Saved: a retry after a later failure mustn't save it twice.
        _answers.remove(item.lift.id);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e, st) {
      await Sentry.captureException(e, stackTrace: st);
      if (mounted) {
        setState(() {
          _saving = false;
          _error = "Couldn't save your maxes. Check your connection and try again.";
        });
      }
    }
  }

  Future<void> _enter(MaxCheckItem item) async {
    final previous = _answers[item.lift.id];
    final entered = await showMaxEntrySheet(
      context,
      title: item.hasMax ? "Today's max" : 'Enter max',
      subtitle: "${item.lift.name} · a weight you've lifted recently, not a guess",
      doneLabel: 'Use this max',
      initialKg: previous is MaxEntered
          ? previous.weightKg
          : (item.suggestion != null
              ? roundSuggestedMaxKg(item.suggestion!.kg, ref.read(unitPreferenceProvider))
              : item.maxes?.entry.weightKg),
      pr: item.maxes?.pr,
      initialReps: previous is MaxEntered ? previous.reps : (item.suggestion != null ? 1 : (item.maxes?.entry.reps ?? 1)),
    );
    if (entered == null || !mounted) return;
    setState(() => _answers[item.lift.id] = MaxEntered(weightKg: entered.weightKg, reps: entered.reps));
  }

  void _answer(MaxCheckItem item, MaxAnswer? answer) => setState(() {
        if (answer == null) {
          _answers.remove(item.lift.id);
        } else {
          _answers[item.lift.id] = answer;
        }
      });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = NomorexTokens.of(context).palette;
    final unit = ref.watch(unitPreferenceProvider);
    final total = _items.length;
    final answered = _items.where((i) => _answers.containsKey(i.lift.id)).length;
    final upToDate = widget.checkIn.upToDate;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Check your maxes', style: theme.textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(
            '${widget.programName} sets its loads from these. Starts ${formatDate(widget.startDate)}.',
            style: theme.textTheme.bodySmall?.copyWith(color: palette.fg2),
          ),
          const SizedBox(height: 16),
          ListGroup(
            children: [
              for (final item in _items)
                GroupableTile(
                  key: ValueKey('max_check_${item.lift.id}'),
                  child: item.suggestion != null
                      ? _SuggestedLift(
                          item: item,
                          unit: unit,
                          answer: _answers[item.lift.id],
                          onAnswer: (a) => _answer(item, a),
                          onEnter: () => _enter(item),
                        )
                      : item.hasMax
                      ? _StaleLift(
                          item: item,
                          unit: unit,
                          answer: _answers[item.lift.id],
                          onAnswer: (a) => a is MaxEntered ? _enter(item) : _answer(item, a),
                          onEnter: () => _enter(item),
                        )
                      : _NoMaxLift(
                          item: item,
                          unit: unit,
                          answer: _answers[item.lift.id],
                          onEnter: () => _enter(item),
                          onLater: () => _answer(item, const MaxLater()),
                          onChange: () => _answer(item, null),
                        ),
                ),
            ],
          ),
          if (upToDate.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              upToDate.length == 1
                  ? "${upToDate.single} is up to date, so it isn't listed."
                  : "${_joinNames(upToDate)} are up to date, so they aren't listed.",
              key: const Key('max_check_up_to_date'),
              style: theme.textTheme.bodySmall?.copyWith(color: palette.fg3),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error)),
          ],
          const SizedBox(height: 20),
          FilledButton(
            key: const Key('max_check_start'),
            onPressed: _saving ? null : _start,
            child: _saving
                ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : Text(answered == total ? 'Start program' : 'Start program ($answered of $total checked)'),
          ),
          const SizedBox(height: 4),
          TextButton(
            key: const Key('max_check_skip'),
            onPressed: _saving ? null : () => Navigator.pop(context, true),
            child: const Text('Skip and start'),
          ),
        ],
      ),
    );
  }
}

/// "A", "A and B", "A, B and C".
String _joinNames(List<String> names) =>
    names.length < 2 ? names.join() : '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';

/// A lift whose current max is older than 12 weeks: Yes, Enter today's or
/// Not sure, with what the answer will save beneath.
class _StaleLift extends StatelessWidget {
  const _StaleLift({
    required this.item,
    required this.unit,
    required this.answer,
    required this.onAnswer,
    required this.onEnter,
  });

  final MaxCheckItem item;
  final String unit;
  final MaxAnswer? answer;
  final ValueChanged<MaxAnswer> onAnswer;
  final VoidCallback onEnter;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    final palette = tokens.palette;
    final maxes = item.maxes!;
    final current = formatResolvedWeight(maxes.max.kg, unit, estimated: maxes.max.isEstimated);
    final id = item.lift.id;
    final selected = switch (answer) {
      MaxKeep() => 'yes',
      MaxEntered() => 'enter',
      MaxNotSure() => 'not',
      _ => null,
    };
    final summary = switch (answer) {
      MaxKeep() => Text('Keeping $current, checked today', style: theme.textTheme.bodySmall),
      MaxNotSure() => Text.rich(TextSpan(
          style: theme.textTheme.bodySmall,
          children: [
            TextSpan(text: 'Start from ${(kNotSureShare * 100).round()}% of it: '),
            TextSpan(
              text: formatResolvedWeight(maxes.max.kg * kNotSureShare, unit, estimated: maxes.max.isEstimated),
              style: tokens.weightSm.copyWith(color: palette.fg1),
            ),
            const TextSpan(text: '.'),
          ],
        )),
      MaxEntered(:final weightKg, :final reps) => _Entered(weightKg: weightKg, reps: reps, unit: unit, onChange: onEnter),
      _ => null,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(child: Text(item.lift.name, style: theme.textTheme.titleSmall)),
            Text(current, style: tokens.weightSm.copyWith(color: palette.fg1)),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          'Set ${formatDate(maxes.entry.currentMaxDate)}, ${timeAgoLabel(maxes.entry.currentMaxDate, DateTime.now())}. Still about right?',
          style: theme.textTheme.bodySmall?.copyWith(color: palette.fg2),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<String>(
            key: ValueKey('max_check_answer_$id'),
            showSelectedIcon: false,
            emptySelectionAllowed: true,
            segments: [
              ButtonSegment(value: 'yes', label: Text('Yes', key: ValueKey('max_check_yes_$id'))),
              ButtonSegment(value: 'enter', label: Text("Enter today's", key: ValueKey('max_check_enter_$id'))),
              ButtonSegment(value: 'not', label: Text('Not sure', key: ValueKey('max_check_not_sure_$id'))),
            ],
            selected: selected == null ? const <String>{} : {selected},
            onSelectionChanged: (s) {
              // Tapping the chosen segment again leaves it chosen; Change
              // reopens an entered max.
              final pick = s.isEmpty ? selected : s.single;
              switch (pick) {
                case 'yes':
                  onAnswer(const MaxKeep());
                case 'enter':
                  onAnswer(const MaxEntered(weightKg: 0, reps: 1));
                case 'not':
                  onAnswer(const MaxNotSure());
              }
            },
          ),
        ),
        if (summary != null) ...[
          const SizedBox(height: 8),
          KeyedSubtree(key: ValueKey('max_check_summary_$id'), child: summary),
        ],
      ],
    );
  }
}

/// A lift whose logged sets point away from its current max (#234): the
/// suggestion card, then once answered what will be saved, with Change.
class _SuggestedLift extends StatelessWidget {
  const _SuggestedLift({
    required this.item,
    required this.unit,
    required this.answer,
    required this.onAnswer,
    required this.onEnter,
  });

  final MaxCheckItem item;
  final String unit;
  final MaxAnswer? answer;
  final ValueChanged<MaxAnswer?> onAnswer;
  final VoidCallback onEnter;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    final suggestion = item.suggestion!;
    final id = item.lift.id;
    final current = formatWeightForPreference(suggestion.currentKg, unit);
    final answer = this.answer;
    if (answer == null) {
      return MaxSuggestionCard(
        exerciseName: item.lift.name,
        suggestion: suggestion,
        unit: unit,
        place: SuggestionPlace.checkIn,
        onUse: () => onAnswer(MaxUseSuggested(
          weightKg: roundSuggestedMaxKg(suggestion.kg, unit),
          sourceSetId: suggestion.sourceSetId,
        )),
        onEnterOwn: onEnter,
        onKeep: () => onAnswer(const MaxKeep()),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(child: Text(item.lift.name, style: theme.textTheme.titleSmall)),
            Text(current, style: tokens.weightSm.copyWith(color: tokens.palette.fg1)),
          ],
        ),
        const SizedBox(height: 4),
        KeyedSubtree(
          key: ValueKey('max_check_summary_$id'),
          child: switch (answer) {
            MaxEntered(:final weightKg, :final reps) =>
              _Entered(weightKg: weightKg, reps: reps, unit: unit, onChange: onEnter),
            _ => Row(
                children: [
                  Expanded(
                    child: Text(
                      switch (answer) {
                        MaxUseSuggested(:final weightKg) => 'Use ${formatWeightForPreference(weightKg, unit)}',
                        _ => 'Keeping $current',
                      },
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  TextButton(onPressed: () => onAnswer(null), child: const Text('Change')),
                ],
              ),
          },
        ),
      ],
    );
  }
}

/// A lift with no max: Enter max or Set later.
class _NoMaxLift extends StatelessWidget {
  const _NoMaxLift({
    required this.item,
    required this.unit,
    required this.answer,
    required this.onEnter,
    required this.onLater,
    required this.onChange,
  });

  final MaxCheckItem item;
  final String unit;
  final MaxAnswer? answer;
  final VoidCallback onEnter;
  final VoidCallback onLater;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    final palette = tokens.palette;
    final id = item.lift.id;
    final answer = this.answer;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(child: Text(item.lift.name, style: theme.textTheme.titleSmall)),
            Text('No max yet', style: theme.textTheme.bodySmall?.copyWith(color: palette.fg3)),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          'Without one, its percentage sets show "No 1RM yet".',
          style: theme.textTheme.bodySmall?.copyWith(color: palette.fg2),
        ),
        const SizedBox(height: 10),
        KeyedSubtree(
          key: ValueKey('max_check_summary_$id'),
          child: switch (answer) {
            MaxEntered(:final weightKg, :final reps) =>
              _Entered(weightKg: weightKg, reps: reps, unit: unit, onChange: onEnter),
            MaxLater() => Row(
                children: [
                  Expanded(
                    child: Text('Set later. Its sets show "No 1RM yet".', style: theme.textTheme.bodySmall),
                  ),
                  TextButton(onPressed: onChange, child: const Text('Change')),
                ],
              ),
            _ => Row(
                children: [
                  OutlinedButton(
                    key: ValueKey('max_check_enter_$id'),
                    style: tokens.secondaryButtonStyle.copyWith(
                      minimumSize: const WidgetStatePropertyAll(Size(64, 40)),
                      padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 14)),
                    ),
                    onPressed: onEnter,
                    child: const Text('Enter max'),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    key: ValueKey('max_check_later_$id'),
                    onPressed: onLater,
                    child: const Text('Set later'),
                  ),
                ],
              ),
          },
        ),
      ],
    );
  }
}

/// "175 lbs × 1, today" with Change, for an entered max.
class _Entered extends StatelessWidget {
  const _Entered({required this.weightKg, required this.reps, required this.unit, required this.onChange});

  final double weightKg;
  final int reps;
  final String unit;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    return Row(
      children: [
        Expanded(
          child: Text.rich(TextSpan(
            style: theme.textTheme.bodySmall,
            children: [
              TextSpan(
                text: '${formatWeightForPreference(weightKg, unit)} × $reps',
                style: tokens.weightSm.copyWith(color: tokens.palette.fg1),
              ),
              const TextSpan(text: ', today'),
            ],
          )),
        ),
        TextButton(onPressed: onChange, child: const Text('Change')),
      ],
    );
  }
}
