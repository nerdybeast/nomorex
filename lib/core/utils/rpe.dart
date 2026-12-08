/// RPE (rate of perceived exertion) is prescribed and logged on a 1–10 scale
/// in half steps, e.g. "RPE 7.5".
const double kRpeMin = 1;
const double kRpeMax = 10;
const double kRpeStep = 0.5;

/// "8", "7.5": at most one decimal, no trailing ".0".
String formatRpe(double rpe) {
  final fixed = rpe.toStringAsFixed(1);
  return fixed.endsWith('.0') ? fixed.substring(0, fixed.length - 2) : fixed;
}

/// "RPE 8" or "RPE 6–7", or null when no RPE is prescribed so callers can
/// leave it out entirely. A range collapsed to one number reads as one.
String? formatRpeTarget(double? rpeMin, double? rpeMax) {
  if (rpeMin == null) return null;
  if (rpeMax == null || rpeMax == rpeMin) return 'RPE ${formatRpe(rpeMin)}';
  return 'RPE ${formatRpe(rpeMin)}–${formatRpe(rpeMax)}';
}

/// The effort question's choices, as reps left: None, 1, 2 and 3+ (#233).
/// RPE counts reps in reserve, so each one is 10 minus the reps left.
const List<int> kRepsLeftChoices = [0, 1, 2, 3];

/// The RPE a "how many more could you have done?" answer is stored as:
/// None = 10, 1 = 9, 2 = 8, 3+ = 7.
double rpeForRepsLeft(int repsLeft) => (10 - repsLeft.clamp(0, 3)).toDouble();

/// The effort choice a logged RPE reads back as: the nearest of None, 1, 2
/// and 3+, so an 8.5 from an older log reads as one of them (a tie goes to
/// fewer reps left, the harder reading) and anything 7 or easier as 3+.
/// Null when no RPE was logged.
int? repsLeftForRpe(double? rpe) {
  if (rpe == null) return null;
  return (10 - rpe).clamp(0, 3).floor();
}

/// "None", "1", "2", "3+": the effort choice as its segment reads.
String repsLeftChoiceLabel(int repsLeft) => switch (repsLeft) {
      0 => 'None',
      >= 3 => '3+',
      _ => '$repsLeft',
    };

/// "Nothing left · RPE 10", "1 more · RPE 9", "3 or more · RPE 7 or easier":
/// the line under the choices, which teaches the RPE each one stands for.
String repsLeftLine(int repsLeft) => switch (repsLeft) {
      0 => 'Nothing left · RPE 10',
      1 => '1 more · RPE 9',
      2 => '2 more · RPE 8',
      _ => '3 or more · RPE 7 or easier',
    };
