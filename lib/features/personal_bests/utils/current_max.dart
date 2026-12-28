import '../../../core/utils/one_rep_max_formula.dart';
import '../../../shared/models/one_rep_max.dart';
import '../models/personal_best.dart';
import 'pr_records.dart';
import 'recent_prs.dart';

/// A current max older than this is "stale": the Maxes view asks whether it
/// still holds (#231). Twelve weeks, about one training block.
const Duration kCurrentMaxStaleAfter = Duration(days: 84);

/// A lift's current max, beside its all-time PR.
class LiftMaxes {
  const LiftMaxes({required this.entry, required this.max, this.pr});

  /// The entry the current max comes from: the latest usable one, the same
  /// entry `oneRepMaxProvider` resolves percentages from.
  final PersonalBest entry;

  /// [entry]'s 1RM: as lifted for a single, estimated otherwise.
  final OneRepMax max;

  /// The all-time PR (`allTimePr()`), or null when the lifter has only an
  /// estimate from a workout.
  final PersonalBest? pr;

  /// The current max is the PR, or the same lift again.
  bool get isPr {
    final pr = this.pr;
    return pr != null &&
        entry.isLifted &&
        entry.reps == pr.reps &&
        (entry.weightKg - pr.weightKg).abs() < kSameLiftToleranceKg;
  }
}

/// [weightKg] × [reps] as a 1RM: as lifted for a single, estimated with
/// [formula] otherwise, and null past the reps the formulas can use.
OneRepMax? oneRepMaxOf(double weightKg, int reps, OneRepMaxFormula formula) {
  if (reps == 1) return OneRepMax.measured(weightKg);
  final est = estimateOneRepMaxKg(weightKg: weightKg, reps: reps, formula: formula);
  return est == null ? null : OneRepMax.estimated(est);
}

/// Works out [LiftMaxes] from one lift's entries, or null when it has no
/// current max: nothing sets one, or every entry that would is past
/// [kMaxEstimableReps].
///
/// Mirrors `foldOneRepMaxes`: newest first by [compareByCurrentMax], skipping
/// entries the formulas can't use, so the number shown is the one the lifter's
/// percentages are worked out from.
LiftMaxes? liftMaxes(List<PersonalBest> entries, OneRepMaxFormula formula) {
  final sorted = entries.where((e) => e.setsCurrentMax).toList()..sort(compareByCurrentMax);
  for (final entry in sorted) {
    final max = oneRepMaxOf(entry.weightKg, entry.reps, formula);
    if (max != null) return LiftMaxes(entry: entry, max: max, pr: allTimePr(entries));
  }
  return null;
}

/// Whether a current max set on [date] is older than [kCurrentMaxStaleAfter].
bool isCurrentMaxStale(DateTime date, DateTime now) {
  final day = DateTime(date.year, date.month, date.day);
  final today = DateTime(now.year, now.month, now.day);
  return today.difference(day) > kCurrentMaxStaleAfter;
}

/// How long ago [date] was, for the stale prompt: "3 months ago",
/// "1 year ago". Only used past [kCurrentMaxStaleAfter], so never in weeks.
String timeAgoLabel(DateTime date, DateTime now) {
  var months = (now.year - date.year) * 12 + now.month - date.month;
  if (now.day < date.day) months--;
  if (months < 1) months = 1;
  if (months < 12) return months == 1 ? '1 month ago' : '$months months ago';
  final years = months ~/ 12;
  return years == 1 ? '1 year ago' : '$years years ago';
}

/// The day an entry dated [date] becomes the current max when the lifter
/// chooses it today: today when [date] is an earlier day, or null when it's
/// the same one (`PersonalBest.currentMaxOn`). Without it, a max from a
/// workout finished for yesterday would lose to one set this morning.
DateTime? currentMaxOnFor(DateTime date, {DateTime? now}) {
  final today = now ?? DateTime.now();
  return DateTime(date.year, date.month, date.day).isBefore(DateTime(today.year, today.month, today.day)) ? today : null;
}
