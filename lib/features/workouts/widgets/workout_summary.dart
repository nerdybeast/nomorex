import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../utils/set_target.dart';
import '../../profile/providers/profile_provider.dart';
import '../../../shared/models/set_measure.dart';
import '../../../core/utils/distance_converter.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/rpe.dart';
import '../../../core/utils/weight_converter.dart';
import '../../../shared/models/one_rep_max.dart';
import '../../../shared/models/set_type.dart';
import '../../../shared/widgets/list_group.dart';
import '../../../shared/widgets/summary_card.dart' show pluralize;
import '../models/workout.dart';
import '../models/workout_exercise.dart';
import '../models/workout_set.dart';
import '../utils/set_resolver.dart';
import '../utils/session_maxes.dart';
import '../utils/set_result.dart';
import 'live_set_row.dart';
import 'session_maxes.dart';

/// A workout session's results: sets done, skipped and the total load, then
/// every set of every exercise as logged, changed ("was 100 kg"), "as
/// prescribed" or skipped.
///
/// On the Finish screen it's what finishing will save: each line opens the
/// Log set sheet through [onLog], and an open-load set nobody logged gets a
/// card asking for its weight (saving without it records the reps only).
/// With [readOnly] (a finished session) it's the record: no note, no card,
/// no taps, and percentage loads come from what was stored, so pass no 1RMs.
class WorkoutSummary extends ConsumerWidget {
  const WorkoutSummary({
    super.key,
    required this.workout,
    required this.unit,
    this.oneRepMaxes = const {},
    this.oneRepMaxesByName = const {},
    this.onLog,
    this.readOnly = false,
    this.asPlan = false,
    this.belowFacts,
    this.badges = const {},
  });

  final Workout workout;

  /// The profile's unit preference: 'kg', 'lbs' or 'both'.
  final String unit;
  final Map<String, OneRepMax> oneRepMaxes;
  final Map<String, OneRepMax> oneRepMaxesByName;

  /// Opens the log sheet for a set (its label, its prescribed load); null
  /// while saving, and always null when [readOnly].
  final void Function(WorkoutSet set, String label, double? prescribedKg)? onLog;
  final bool readOnly;

  /// On "I already did this" (#269) the question is whether it went as
  /// planned: no totals, and each line compares with the plan.
  final bool asPlan;

  /// Goes between the totals and the sets: what the workout achieved.
  final Widget? belowFacts;

  /// What some sets achieved, by set id, shown in place of their tags.
  final Map<String, SetBadge> badges;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = NomorexTokens.of(context);
    final p = tokens.palette;
    final onLog = readOnly ? null : this.onLog;

    final lines = <WorkoutExercise, List<_SummaryLine>>{
      for (final ex in workout.exercises)
        ex: [
          for (final s in ex.sets)
            _SummaryLine.of(
              s,
              ex,
              prescribedWeightKgIn(s, ex, byExerciseId: oneRepMaxes, byExerciseName: oneRepMaxesByName),
            ),
        ],
    };
    final totals = workoutTotals(workout, byExerciseId: oneRepMaxes, byExerciseName: oneRepMaxesByName);
    final needWeight = readOnly
        ? const <_SummaryLine>[]
        : [
            for (final ls in lines.values)
              for (final l in ls)
                if (l.needsWeight) l,
          ];
    // A score nobody recorded: finishing leaves it empty, so say so (it
    // doesn't stop the finish).
    final needScore = readOnly
        ? const <_SummaryLine>[]
        : [
            for (final ls in lines.values)
              for (final l in ls)
                if (scoreMissing(l.set)) l,
          ];
    // The total in the profile's unit; with "both", lbs first and kg under
    // it, as weights read everywhere else.
    final volumeUnit = unit == 'both' ? 'lbs' : logUnit(unit);
    final lifterDistanceUnit = ref.watch(distanceUnitProvider);
    final totalDistanceUnit = totals.distanceUnit ?? lifterDistanceUnit;
    // A session of only rows and bikes has no load to total.
    final showLoad = totals.volumeKg > 0 || (totals.distanceM == 0 && totals.calories == 0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!asPlan) SummaryFacts(
          key: const Key('finish_summary_facts'),
          cells: [
            ('${totals.done}/${totals.total}', 'Sets done', null),
            ('${totals.skipped}', 'Skipped', null),
            if (showLoad)
              (
                formatTotalWeight(totals.volumeKg, volumeUnit).split(' ').first,
                '$volumeUnit lifted',
                unit == 'both' ? formatTotalWeight(totals.volumeKg, 'kg') : null,
              ),
            if (totals.distanceM > 0)
              (
                formatDistance(totals.distanceM, totalDistanceUnit).split(' ').first,
                formatDistance(totals.distanceM, totalDistanceUnit).split(' ').last,
                null,
              ),
            if (totals.calories > 0) (formatCaloriesRange(totals.calories, null).split(' ').first, 'cal', null),
          ],
        ),
        ?belowFacts,
        if (needWeight.isNotEmpty) ...[
          const SizedBox(height: 16),
          _NeedsCard(
            key: const Key('finish_needs_weight'),
            buttonKey: const Key('finish_add_weight'),
            title: needWeight.length == 1 ? '1 set needs a weight' : '${needWeight.length} sets need a weight',
            body: '${needWeight.first.exercise.exerciseName} ${needWeight.first.label.toLowerCase()} had no '
                'prescribed load. Add the weight you used, or skip it.',
            onAdd: onLog == null
                ? null
                : () => onLog(needWeight.first.set, needWeight.first.label, needWeight.first.prescribedKg),
          ),
        ],
        if (needScore.isNotEmpty) ...[
          const SizedBox(height: 16),
          _NeedsCard(
            key: const Key('finish_needs_score'),
            buttonKey: const Key('finish_add_score'),
            title: () {
              final measures = {for (final l in needScore) l.set.scoreMeasure!};
              final what = measures.length == 1 ? _scoreNoun(measures.single) : 'a score';
              return needScore.length == 1 ? '1 set needs $what' : '${needScore.length} sets need $what';
            }(),
            body: '${needScore.first.exercise.exerciseName} ${needScore.first.label.toLowerCase()} is scored '
                '${needScore.first.set.scoreMeasure!.scoreLabel}. Add yours, or ${asPlan ? 'save' : 'finish'} without it.',
            onAdd: onLog == null
                ? null
                : () => onLog(needScore.first.set, needScore.first.label, needScore.first.prescribedKg),
          ),
        ],
        if (!readOnly && !asPlan) ...[
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(Icons.info_outline, size: 16, color: p.fg3),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                "Sets you didn't log are saved as prescribed. Tap any set to change it.",
                style: tokens.bodySmall,
              ),
            ),
          ],
        ),
        ],
        const SizedBox(height: 12),
        for (final e in lines.entries)
          if (e.value.isNotEmpty)
            ListGroup(
              margin: const EdgeInsets.only(bottom: 12),
              header: ColoredBox(
                color: p.bg0,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Semantics(
                              header: true,
                              child: Text(
                                e.key.exerciseName,
                                style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                              ),
                            ),
                            if (readOnly)
                              for (final max in exerciseSessionMaxes(e.key))
                                ExerciseSessionMax(max: max, exerciseId: e.key.exerciseId, unit: unit),
                          ],
                        ),
                      ),
                      Text(
                        () {
                          final c = countedSets(e.value, (l) => l.set.setType);
                          return '${c.where((l) => !l.result.isSkipped).length}/${c.length}';
                        }(),
                        style: tokens.eyebrow.copyWith(letterSpacing: 0),
                      ),
                    ],
                  ),
                ),
              ),
              children: [
                for (final l in e.value)
                  _SummaryRow(
                    line: l,
                    preference: unit,
                    badge: badges[l.set.id],
                    asPlan: asPlan,
                    onTap: onLog == null ? null : () => onLog(l.set, l.label, l.prescribedKg),
                  ),
              ],
            ),
      ],
    );
  }
}

/// What a set achieved: "PR" with the trophy, or "Best 3" with the medal.
class SetBadge {
  const SetBadge.pr()
      : isPr = true,
        label = 'PR';
  const SetBadge.best(int reps)
      : isPr = false,
        label = 'Best $reps';

  final bool isPr;
  final String label;
}

/// One set as the summary shows it.
class _SummaryLine {
  _SummaryLine(this.set, this.exercise, this.prescribedKg, this.number, this.label)
      : result = setResultOf(set, prescribedKg);

  factory _SummaryLine.of(WorkoutSet set, WorkoutExercise exercise, double? prescribedKg) {
    final n = exercise.sets.where((o) => o.setType == set.setType).toList().indexOf(set) + 1;
    final label = set.setType.isWorking ? 'Set $n' : '${set.setType.label} set $n';
    return _SummaryLine(set, exercise, prescribedKg, n, label);
  }

  final WorkoutSet set;
  final WorkoutExercise exercise;
  final double? prescribedKg;
  final int number;
  final String label;
  final SetResult result;

  bool get needsWeight => !result.isSkipped && isOpenLoad(set.weightMode) && result.weightKg == null;
}

class _SummaryRow extends ConsumerWidget {
  const _SummaryRow({required this.line, required this.preference, required this.onTap, this.badge, this.asPlan = false});

  final _SummaryLine line;

  /// The profile's unit preference: 'kg', 'lbs' or 'both'.
  final String preference;
  final VoidCallback? onTap;
  final SetBadge? badge;
  final bool asPlan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = NomorexTokens.of(context);
    final p = tokens.palette;
    final r = line.result;
    final set = line.set;

    // A time, distance or calories set reads as its amount (what was logged,
    // else the prescription's bottom) and any score recorded with it:
    // "500 m · 1:42". A reps set reads as before.
    final distanceUnit = distanceUnitFor(line.exercise.distanceUnit, ref.watch(distanceUnitProvider), setUnit: set.distanceUnit);
    String? amount;
    if (!set.measure.isReps) {
      amount = r.amount == null ? '?' : measuresLine(set, distanceUnit, amount: r.amount);
    }
    // What a reps set recorded besides its reps ("50 reps" for time).
    final extras = set.measure.isReps ? measuresLine(set, distanceUnit) : '';

    final String main;
    final TextStyle mainStyle;
    if (r.isSkipped) {
      main = 'Skipped';
      mainStyle = tokens.bodySmall.copyWith(color: p.fg3);
    } else if (line.needsWeight) {
      main = 'Weight needed';
      mainStyle = tokens.bodySmall.copyWith(color: p.primaryText, fontWeight: FontWeight.w500);
    } else if (r.weightKg == null) {
      main = amount ?? pluralize(r.reps ?? 0, 'rep');
      mainStyle = tokens.weight.copyWith(color: p.fg1);
    } else if (amount != null) {
      main = '$amount @ ${formatWeightForPreference(r.weightKg!, preference)}';
      mainStyle = tokens.weight.copyWith(color: p.fg1);
    } else {
      main = '${r.reps ?? '?'} × ${formatWeightForPreference(r.weightKg!, preference)}';
      mainStyle = tokens.weight.copyWith(color: p.fg1);
    }

    final tags = <String>[
      if (r.kind == SetResultKind.assumed && !line.needsWeight) asPlan ? 'as planned' : 'as prescribed',
      if (r.weightChanged) '${asPlan ? 'planned' : 'was'} ${formatWeightForPreference(r.prescribedKg!, preference)}',
      if (r.repsDiffer(set)) '${asPlan ? 'planned' : 'target'} ${set.targetReps}${set.targetRepsMax != null ? '–${set.targetRepsMax}' : ''}',
      if (r.amountDiffers(set))
        '${asPlan ? 'planned' : 'target'} ${setTarget(measure: set.measure, targetAmount: set.targetAmount, targetAmountMax: set.targetAmountMax, distanceUnit: distanceUnit)}',
      if (extras.isNotEmpty && !r.isSkipped) extras,
      if (scoreMissing(set) && !r.isSkipped) 'no ${set.scoreMeasure!.label.toLowerCase()}',
      if (line.needsWeight) amount ?? pluralize(r.reps ?? 0, 'rep'),
      if (r.rpe case final rpe? when !r.isSkipped) 'RPE ${formatRpe(rpe)}',
    ];
    final asLogged = r.kind == SetResultKind.logged && tags.isEmpty;

    return Semantics(
      container: true,
      button: onTap != null,
      label: ['${line.label}: $main', ?badge?.label, ...tags].join(', '),
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('finish_set_${set.id}'),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                SizedBox(
                  width: 28,
                  child: Text(
                    set.setType.isWorking ? '${line.number}' : '${set.setType.label[0]}${line.number}',
                    style: tokens.weightXs.copyWith(color: p.fg3),
                  ),
                ),
                Expanded(child: Text(main, style: mainStyle)),
                if (badge case final badge?) ...[
                  Icon(
                    badge.isPr ? Icons.emoji_events_outlined : Icons.military_tech_outlined,
                    size: 16,
                    color: badge.isPr ? p.primaryText : p.info,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    badge.label,
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall!
                        .copyWith(color: badge.isPr ? p.primaryText : p.info, fontWeight: FontWeight.w500),
                  ),
                ] else if (asLogged)
                  Icon(Icons.check, size: 16, color: p.primaryText)
                else if (tags.isNotEmpty)
                  // Its own width, so the result keeps the rest of the row. Capped on
                  // the plan's rows, where "planned 5 · planned 100 kg" is long.
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: asPlan ? 150 : double.infinity),
                    child: Text(
                      tags.join(' · '),
                      textAlign: TextAlign.end,
                      style: Theme.of(context).textTheme.bodySmall!.copyWith(
                        // What went differently stands out from the plan.
                        color: asPlan && r.kind == SetResultKind.logged ? p.fg1 : p.fg2,
                      ),
                    ),
                  ),
                if (asPlan) ...[
                  const SizedBox(width: 8),
                  Icon(Icons.chevron_right, size: 20, color: p.fg3),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Totals side by side in one bordered box.
class SummaryFacts extends StatelessWidget {
  const SummaryFacts({super.key, required this.cells});

  /// Value, label, and an optional second line under the label.
  final List<(String, String, String?)> cells;

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    final p = tokens.palette;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.bg1,
        border: Border.all(color: p.borderDefault),
        borderRadius: BorderRadius.circular(10),
      ),
      child: IntrinsicHeight(
        child: Row(
          children: [
            for (final (i, (value, label, extra)) in cells.indexed) ...[
              if (i > 0) VerticalDivider(width: 1, thickness: 1, color: p.borderSubtle),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(value, style: tokens.stat),
                      Text(label, style: Theme.of(context).textTheme.bodySmall!.copyWith(color: p.fg2)),
                      if (extra != null) Text(extra, style: tokens.weightXs.copyWith(color: p.fg3)),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}


/// "a time", "a distance", "calories", "reps": what a missing score asks for.
String _scoreNoun(SetMeasure m) => switch (m) {
      SetMeasure.time => 'a time',
      SetMeasure.distance => 'a distance',
      SetMeasure.calories => 'calories',
      SetMeasure.reps => 'reps',
    };

/// An orange card above the sets: something worth adding before the
/// finish, with an Add button that opens the first such set.
class _NeedsCard extends StatelessWidget {
  const _NeedsCard({super.key, required this.buttonKey, required this.title, required this.body, required this.onAdd});

  final Key buttonKey;
  final String title;
  final String body;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    final p = tokens.palette;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.primarySubtle,
        border: Border.all(color: p.primaryBorder),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text(body, style: tokens.bodySmall.copyWith(color: p.fg1)),
                ],
              ),
            ),
            const SizedBox(width: 12),
            FilledButton(
              key: buttonKey,
              style: tokens.secondaryButtonStyle.copyWith(minimumSize: const WidgetStatePropertyAll(Size(64, 40))),
              onPressed: onAdd,
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
  }
}
