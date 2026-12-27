import '../models/personal_best.dart';
import 'pr_records.dart';

/// Orders entries newest first by the date they were *lifted*, with the save
/// time breaking ties between entries on the same day.
int compareByRecency(PersonalBest a, PersonalBest b) {
  final byDate = b.date.compareTo(a.date);
  return byDate != 0 ? byDate : b.createdAt.compareTo(a.createdAt);
}

/// Orders entries newest first by when they became the current max: the order
/// `oneRepMaxProvider` picks the current max in.
int compareByCurrentMax(PersonalBest a, PersonalBest b) {
  final byDate = b.currentMaxDate.compareTo(a.currentMaxDate);
  return byDate != 0 ? byDate : b.createdAt.compareTo(a.createdAt);
}

/// Each lift's all-time PR, the most recently set first. A back-filled old PR
/// doesn't jump to the top, and a lighter current max doesn't show at all.
List<PersonalBest> recentPrs(List<PersonalBest> entries) {
  final byLift = <String, List<PersonalBest>>{};
  for (final e in entries) {
    byLift.putIfAbsent(e.exerciseId, () => []).add(e);
  }
  return [for (final lift in byLift.values) ?allTimePr(lift)]..sort(compareByRecency);
}
