import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/weight_converter.dart';
import '../../profile/providers/profile_provider.dart';
import '../../workouts/models/workout.dart';
import '../models/personal_best.dart';
import '../providers/personal_bests_provider.dart';
import '../utils/current_max.dart';
import '../utils/finish_milestones.dart';
import '../utils/max_evidence.dart';
import 'max_suggestion_card.dart';
import 'update_max_sheet.dart';

/// What the lifter answered to one suggestion on the Finish screen, to do
/// once the workout is saved: [save] writes a new current max (null for
/// Keep).
class FinishMaxAnswer {
  const FinishMaxAnswer({required this.exerciseId, this.save});

  /// The lifter's exercise the max belongs to.
  final String exerciseId;
  /// Given the workout's finish as saved, which dates the entry.
  final Future<void> Function(PersonalBestsNotifier notifier, DateTime finishedAt)? save;
}

/// The Finish screen's suggested current maxes (#234): one card per lift
/// whose sets logged in [workout] point away from its current max, in the
/// order the lifts were done. Shows nothing when there's nothing to suggest.
///
/// Answers wait for Save: a new max saved before it would change the 1RM the
/// save resolves this session's unlogged percentage sets from. So answering
/// turns a card into a line saying what Save will do, with Undo, and
/// [onAnswered] hands the Finish screen every answer so far.
class FinishMaxSuggestions extends ConsumerStatefulWidget {
  const FinishMaxSuggestions({super.key, required this.workout, required this.finishedAt, this.skip = const {}, this.onAnswered});

  final Workout workout;

  /// When the workout finished, as the Finish screen shows it: what its sets
  /// are dated by.
  final DateTime finishedAt;

  /// Lifts (by exercise id) a `FinishMilestones` card already covers.
  final Set<String> skip;
  final ValueChanged<List<FinishMaxAnswer>>? onAnswered;

  @override
  ConsumerState<FinishMaxSuggestions> createState() => _FinishMaxSuggestionsState();
}

class _FinishMaxSuggestionsState extends ConsumerState<FinishMaxSuggestions> {
  /// Answers and what each says, by the workout exercise's exercise id.
  final _answers = <String, (FinishMaxAnswer, String)>{};

  void _set(String id, FinishMaxAnswer? answer, [String text = '']) {
    setState(() {
      if (answer == null) {
        _answers.remove(id);
      } else {
        _answers[id] = (answer, text);
      }
    });
    widget.onAnswered?.call([for (final a in _answers.values) a.$1]);
  }

  @override
  Widget build(BuildContext context) {
    final entries = ref.watch(personalBestsProvider).asData?.value;
    if (entries == null) return const SizedBox.shrink();
    final formula = ref.watch(oneRepMaxFormulaProvider);
    final unit = ref.watch(unitPreferenceProvider);
    final now = DateTime.now();
    final today = DateUtils.isSameDay(widget.finishedAt, now) ? ' today' : '';

    final cards = <Widget>[];
    final seen = <String>{};
    for (final exercise in widget.workout.exercises) {
      final id = exercise.exerciseId;
      if (!seen.add(id) || widget.skip.contains(id)) continue;
      if (_answers[id] case (_, final text)) {
        cards.add(MaxSuggestionAnswered(key: ValueKey('max_suggestion_answered_$id'), text: text, onUndo: () => _set(id, null)));
        continue;
      }
      final lift = liftEntries(entries, exerciseId: id, exerciseName: exercise.exerciseName);
      final maxes = liftMaxes(lift, formula);
      if (maxes == null) continue;
      final suggestion = liftSuggestion(
        maxes: maxes,
        workouts: [widget.workout],
        exerciseId: id,
        exerciseName: exercise.exerciseName,
        formula: formula,
        now: widget.finishedAt,
        live: true,
      );
      if (suggestion == null) continue;
      final maxId = maxes.entry.exerciseId;
      final prKg = suggestion.lower ? maxes.pr?.weightKg : null;
      final keepsPr = prKg == null ? '' : ' Your all-time PR stays ${formatWeightForPreference(prKg, unit)}.';
      cards.add(
        MaxSuggestionCard(
          key: ValueKey('max_suggestion_$id'),
          exerciseName: exercise.exerciseName,
          suggestion: suggestion,
          unit: unit,
          prKg: prKg,
          headline: suggestion.lower ? '${exercise.exerciseName} was heavy$today' : '${exercise.exerciseName} moved well$today',
          datedEvidence: false,
          onUse: () {
            final kg = roundSuggestedMaxKg(suggestion.kg, unit);
            _set(
              id,
              FinishMaxAnswer(
                exerciseId: maxId,
                save: (n, finishedAt) => n.acceptSuggestedMax(
                  exerciseId: maxId,
                  weightKg: kg,
                  sourceWorkoutSetId: suggestion.sourceSetId,
                  date: finishedAt,
                ),
              ),
              'Current max becomes ${formatWeightForPreference(kg, unit)} when you save.$keepsPr',
            );
          },
          onEnterOwn: () async {
            final entered = await showMaxEntrySheet(
              context,
              title: 'Current max for ${exercise.exerciseName}',
              subtitle: 'Your next percentage sets will be figured from it.',
              doneLabel: 'Use this max',
              initialKg: roundSuggestedMaxKg(suggestion.kg, unit),
              pr: maxes.pr,
            );
            if (entered == null || !mounted) return;
            final reps = entered.reps == 1 ? '' : ' × ${entered.reps}';
            _set(
              id,
              FinishMaxAnswer(
                exerciseId: maxId,
                save: (n, finishedAt) => n.addPr(
                  exerciseId: maxId,
                  weightKg: entered.weightKg,
                  reps: entered.reps,
                  date: finishedAt,
                  currentMaxOn: currentMaxOnFor(finishedAt),
                  kind: MaxKind.current,
                ),
              ),
              'Current max becomes ${formatWeightForPreference(entered.weightKg, unit)}$reps when you save.$keepsPr',
            );
          },
          onKeep: () => _set(
            id,
            FinishMaxAnswer(exerciseId: maxId),
            'Keeping ${formatWeightForPreference(suggestion.currentKg, unit)}. '
                "We'll ask again if more sets point ${suggestion.lower ? 'lower' : 'higher'}.",
          ),
        ),
      );
    }
    if (cards.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, card) in cards.indexed) ...[if (i > 0) const SizedBox(height: 12), card],
        ],
      ),
    );
  }
}
