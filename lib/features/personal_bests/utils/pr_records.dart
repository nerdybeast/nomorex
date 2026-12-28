import '../models/personal_best.dart';

/// Two weights this close are the same lift: 315 lbs typed in pounds and
/// 142.9 kg typed in kilos.
const double kSameLiftToleranceKg = 0.1;

/// Whether [weightKg] × [reps] beats [best]: more weight, or the same weight
/// for more reps. Anything beats no PR at all. An estimated 1RM never comes
/// into it, so 300 × 5 doesn't beat 305 × 2.
bool beatsPr(double weightKg, int reps, PersonalBest? best) {
  if (best == null) return true;
  final delta = weightKg - best.weightKg;
  if (delta.abs() < kSameLiftToleranceKg) return reps > best.reps;
  return delta > 0;
}

/// Every time a lift's all-time PR was beaten, oldest first (#249): its first
/// lift, then each one that beat the PR standing on its date. [entries] are
/// one lift's.
///
/// Worked out from every weight the lifter says they lifted, whether it was
/// entered as a PR or as a current max, so an old PR entered today takes its
/// place in the history. Estimates (`MaxKind.fromWorkout`) are left out.
List<PersonalBest> prRecords(Iterable<PersonalBest> entries) {
  final lifted = entries.where((e) => e.isLifted).toList()
    ..sort((a, b) {
      final byDate = a.date.compareTo(b.date);
      return byDate != 0 ? byDate : a.createdAt.compareTo(b.createdAt);
    });
  final records = <PersonalBest>[];
  for (final entry in lifted) {
    if (beatsPr(entry.weightKg, entry.reps, records.lastOrNull)) records.add(entry);
  }
  return records;
}

/// The all-time PR among one lift's [entries], or null when nothing was
/// lifted.
PersonalBest? allTimePr(Iterable<PersonalBest> entries) => prRecords(entries).lastOrNull;

/// The PR that stood on [date] (that day's own lifts included), which a lift
/// done then has to beat to belong in the history.
PersonalBest? prOn(DateTime date, Iterable<PersonalBest> entries) =>
    allTimePr(entries.where((e) => !e.date.isAfter(date)));

/// [entry] and everything that repeats it: "Still right?" → Yes saves the
/// same numbers again as a current max, so deleting only the PR would leave
/// the copy to become the PR in its place.
List<PersonalBest> withRepeats(PersonalBest entry, Iterable<PersonalBest> entries) => [
      entry,
      for (final e in entries)
        if (e.id != entry.id &&
            e.kind == MaxKind.current &&
            e.exerciseId == entry.exerciseId &&
            e.reps == entry.reps &&
            (e.weightKg - entry.weightKg).abs() < kSameLiftToleranceKg)
          e,
    ];
