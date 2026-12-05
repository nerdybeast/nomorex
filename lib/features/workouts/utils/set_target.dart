import '../../../core/utils/distance_converter.dart';
import '../../../core/utils/set_time_format.dart';
import '../../../shared/models/set_measure.dart';

/// Calories, "15 cal" or "12–15 cal".
String formatCaloriesRange(double low, double? high) {
  String n(double v) => v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1);
  final lo = n(low);
  final hi = high == null ? lo : n(high);
  return lo == hi ? '$lo cal' : '$lo–$hi cal';
}

/// A non-reps amount stored in seconds, meters or calories, as it reads:
/// "1:00–1:30", "500 m", "15 cal". Reps are written by [repsTarget].
String formatMeasureAmount(SetMeasure measure, double amount, double? amountMax, DistanceUnit distanceUnit) =>
    switch (measure) {
      SetMeasure.time => formatSetTimeRange(amount, amountMax),
      SetMeasure.distance => formatDistanceRange(amount, amountMax, distanceUnit),
      SetMeasure.calories => formatCaloriesRange(amount, amountMax),
      SetMeasure.reps => '${amount.round()}${amountMax == null ? '' : '–${amountMax.round()}'}',
    };

/// One recorded value in [measure]: "30 reps", "1:42", "500 m", "21 cal".
String formatMeasureValue(SetMeasure measure, double value, DistanceUnit distanceUnit) => measure.isReps
    ? '${value.round()} ${value.round() == 1 ? 'rep' : 'reps'}'
    : formatMeasureAmount(measure, value, null, distanceUnit);

/// The reps on their own, for "3 × 8–12": "8–12", "5", or "?" when unset.
String repsTarget(int? reps, int? repsMax) {
  if (reps == null) return '?';
  if (repsMax == null || repsMax == reps) return '$reps';
  return '$reps–$repsMax';
}

/// What one set asks for, before any load: its reps ("8–12"), or its time,
/// distance or calories ("1:00", "500 m", "15 cal"). "?" when a non-reps set
/// has no amount (which the database doesn't allow).
String setTarget({
  required SetMeasure measure,
  int? targetReps,
  int? targetRepsMax,
  double? targetAmount,
  double? targetAmountMax,
  required DistanceUnit distanceUnit,
}) {
  if (measure.isReps) return repsTarget(targetReps, targetRepsMax);
  if (targetAmount == null) return '?';
  return formatMeasureAmount(measure, targetAmount, targetAmountMax, distanceUnit);
}

/// What one set records as its result in [measure]: logged seconds, meters
/// or calories, or reps. Null when nothing was recorded.
double? actualAmountFor(
  SetMeasure measure, {
  int? actualReps,
  double? actualDurationS,
  double? actualDistanceM,
  double? actualCalories,
}) =>
    switch (measure) {
      SetMeasure.reps => actualReps?.toDouble(),
      SetMeasure.time => actualDurationS,
      SetMeasure.distance => actualDistanceM,
      SetMeasure.calories => actualCalories,
    };
