import '../../../core/utils/one_rep_max_formula.dart';
import '../../../shared/models/one_rep_max.dart';
import '../models/personal_best.dart';
import 'all_time_best.dart';
import 'recent_prs.dart';

/// A current max older than this is "stale": the Maxes view asks whether it
/// still holds (#231). Twelve weeks, about one training block.
const Duration kCurrentMaxStaleAfter = Duration(days: 84);

/// A lift's current max and all-time best, as the Maxes view shows them.
class LiftMaxes {
  const LiftMaxes({required this.entry, required this.max, this.best});

  /// The entry the current max comes from: the latest usable one, the same
  /// entry `oneRepMaxProvider` resolves percentages from.
  final PersonalBest entry;

  /// [entry]'s 1RM: as lifted for a single, estimated otherwise.
  final OneRepMax max;

  /// The all-time best (`allTimeBest()`), or null when the current max is
  /// as high: it is [entry] itself, or the lifter has matched it since.
  final PersonalBest? best;

  bool get bestIsCurrent => best == null;
}

/// Works out [LiftMaxes] from one lift's entries, or null when none can give
/// a 1RM (every entry is past [kMaxEstimableReps]).
///
/// Mirrors `foldOneRepMaxes`: newest first by [compareByRecency], skipping
/// entries the formulas can't use, so the number shown is the one the lifter's
/// percentages are worked out from.
LiftMaxes? liftMaxes(List<PersonalBest> entries, OneRepMaxFormula formula) {
  final sorted = [...entries]..sort(compareByRecency);
  for (final pr in sorted) {
    final OneRepMax max;
    if (pr.reps == 1) {
      max = OneRepMax.measured(pr.weightKg);
    } else {
      final est = estimateOneRepMaxKg(weightKg: pr.weightKg, reps: pr.reps, formula: formula);
      if (est == null) continue;
      max = OneRepMax.estimated(est);
    }
    final best = allTimeBest(entries, formula);
    final bestKg = best == null
        ? null
        : estimateOneRepMaxKg(weightKg: best.weightKg, reps: best.reps, formula: formula);
    // A best no higher than the current max (the same entry, or a record the
    // lifter has since matched) is the current max: "Also your best".
    final beaten = best != null && best.id != pr.id && bestKg != null && bestKg > max.kg + 0.01;
    return LiftMaxes(entry: pr, max: max, best: beaten ? best : null);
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
