import '../../../core/utils/weight_converter.dart';
import '../models/personal_best.dart';
import 'pr_records.dart';

/// "1 rep" / "3 reps".
String repsLabel(int reps) => reps == 1 ? '1 rep' : '$reps reps';

/// A lift in a sentence: "315 lbs × 2".
String liftLabel(double weightKg, int reps, String unit) => '${formatShortWeight(weightKg, unit)} × $reps';

/// What a PR added to the one before it: "+10 lbs", "+1 rep" at the same
/// weight, or "First PR".
String prGainLabel(PersonalBest pr, PersonalBest? before, String unit) {
  if (before == null) return 'First PR';
  final delta = pr.weightKg - before.weightKg;
  if (delta.abs() < kSameLiftToleranceKg) return '+${repsLabel(pr.reps - before.reps)}';
  return '+${formatShortWeight(delta, unit)}';
}
