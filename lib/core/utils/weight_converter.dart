double kgToLbs(double kg) => kg * 2.20462262;
double lbsToKg(double lbs) => lbs * 0.45359237;

// Caps precision at 1 decimal place but drops a trailing ".0" so a whole
// number reads as "205", not "205.0" — mirrors NumberStepperField's display
// formatting so input and read-only weight displays agree.
String _trimTrailingZeros(String fixed) {
  if (!fixed.contains('.')) return fixed;
  final trimmed = fixed.replaceFirst(RegExp(r'0+$'), '');
  return trimmed.endsWith('.') ? trimmed.substring(0, trimmed.length - 1) : trimmed;
}

/// Formats a weight stored in kg for display in the user's preferred unit.
/// Rounds to 1 decimal place, trimmed of a trailing ".0" for whole numbers.
String formatWeight(double weightKg, String unit) {
  final value = unit == 'lbs' ? kgToLbs(weightKg) : weightKg;
  return '${_trimTrailingZeros(value.toStringAsFixed(1))} $unit';
}

/// Formats a weight stored in kg for display in both units at once
/// (e.g. "192 lbs / 87.5 kg"). The lbs side is an approximate derived
/// conversion, so it's rounded to a whole number; the kg side is the
/// canonical stored value, so it keeps whatever precision the user entered.
String formatWeightBoth(double weightKg) {
  final lbs = kgToLbs(weightKg).round();
  final kg = _trimTrailingZeros(weightKg.toStringAsFixed(1));
  return '$lbs lbs / $kg kg';
}

/// Formats a weight stored in kg according to the user's unit preference —
/// both units at once when the preference is 'both', otherwise just the one.
String formatWeightForPreference(double weightKg, String preference) {
  return preference == 'both'
      ? formatWeightBoth(weightKg)
      : formatWeight(weightKg, preference);
}

/// A weight resolved from a 1RM, marked when that 1RM was estimated from a
/// multi-rep PR rather than measured as a true single. Centralized so the
/// marker can't drift between the workout, program, and community screens.
String formatResolvedWeight(
  double weightKg,
  String preference, {
  required bool estimated,
}) {
  final formatted = formatWeightForPreference(weightKg, preference);
  return estimated ? '$formatted (est.)' : formatted;
}

/// Formats a weight range stored in kg ("100–107.5 kg", "220–237 lbs /
/// 100–107.5 kg"), or a single weight when [highKg] is null. When both ends
/// round to the same displayed number, it shows that number once.
String formatWeightRangeForPreference(double lowKg, double? highKg, String preference) {
  if (highKg == null) return formatWeightForPreference(lowKg, preference);
  String span(String a, String b) => a == b ? a : '$a–$b';
  if (preference == 'both') {
    final lbs = span('${kgToLbs(lowKg).round()}', '${kgToLbs(highKg).round()}');
    final kg = span(_trimTrailingZeros(lowKg.toStringAsFixed(1)),
        _trimTrailingZeros(highKg.toStringAsFixed(1)));
    return '$lbs lbs / $kg kg';
  }
  String one(double kg) => _trimTrailingZeros(
      (preference == 'lbs' ? kgToLbs(kg) : kg).toStringAsFixed(1));
  return '${span(one(lowKg), one(highKg))} $preference';
}

/// [formatResolvedWeight] for a range: the ` (est.)` marker applies to the
/// whole range, since both ends come from the same 1RM.
String formatResolvedWeightRange(
  double lowKg,
  double? highKg,
  String preference, {
  required bool estimated,
}) {
  final formatted = formatWeightRangeForPreference(lowKg, highKg, preference);
  return estimated ? '$formatted (est.)' : formatted;
}

/// A large total in whole units with thousands separators, "7,081 lbs":
/// the total load lifted in a workout.
String formatTotalWeight(double weightKg, String unit) {
  final n = (unit == 'lbs' ? kgToLbs(weightKg) : weightKg).round();
  final digits = n.toString();
  final out = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
    out.write(digits[i]);
  }
  return '$out $unit';
}

/// [formatTotalWeight] by the user's unit preference: "7,081 lbs / 3,212 kg"
/// for 'both', in the same order as [formatWeightBoth].
String formatTotalWeightForPreference(double weightKg, String preference) => preference == 'both'
    ? '${formatTotalWeight(weightKg, 'lbs')} / ${formatTotalWeight(weightKg, 'kg')}'
    : formatTotalWeight(weightKg, preference);

/// A weight short enough for a button or a tight row: one unit, lbs for a
/// 'both' lifter, rounded there as [formatWeightBoth] rounds it.
String formatShortWeight(double weightKg, String preference) => preference == 'both'
    ? '${kgToLbs(weightKg).round()} lbs'
    : formatWeight(weightKg, preference);

/// A signed change in weight by the user's unit preference: "+10 kg",
/// "−5 lbs", "+22 lbs / +10 kg" for 'both'.
String formatWeightChangeForPreference(double deltaKg, String preference) {
  final sign = deltaKg < 0 ? '−' : '+';
  if (preference == 'both') {
    final kg = deltaKg.abs();
    return '$sign${kgToLbs(kg).round()} lbs / $sign${_trimTrailingZeros(kg.toStringAsFixed(1))} kg';
  }
  return '$sign${formatWeight(deltaKg.abs(), preference)}';
}
