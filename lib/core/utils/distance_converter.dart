/// Distances are stored in meters everywhere (`target_amount` on a distance
/// set, `actual_distance_m`). Like weights, they're converted only at the
/// display and input boundary, by the lifter's distance unit
/// (`profiles.distance_unit`), which an exercise can override
/// (`exercises.distance_unit`: ergs read in meters everywhere).
library;

const kMetersPerYard = 0.9144;
const kMetersPerMile = 1609.344;

/// The lifter's distance unit: metric shows m and km, imperial yd and mi.
enum DistanceUnit {
  metric('metric', 'Metric'),
  imperial('imperial', 'Imperial');

  const DistanceUnit(this.dbValue, this.label);

  /// The value stored in `profiles.distance_unit` / `exercises.distance_unit`.
  final String dbValue;
  final String label;

  /// The unit stored as [value]; anything unknown reads as metric, the
  /// column's default.
  static DistanceUnit fromDb(Object? value) => tryFromDb(value) ?? metric;

  /// [fromDb] for the nullable `exercises.distance_unit`, where null means
  /// "follow the lifter".
  static DistanceUnit? tryFromDb(Object? value) {
    for (final u in values) {
      if (u.dbValue == value) return u;
    }
    return null;
  }
}

/// The unit a distance shows in: the set's own when it was written in one
/// ("1 mi", recorded as `distance_unit`), else the exercise's when the
/// catalog pins one (an erg), otherwise the lifter's.
DistanceUnit distanceUnitFor(DistanceUnit? exerciseUnit, DistanceUnit preference, {DistanceUnit? setUnit}) =>
    setUnit ?? exerciseUnit ?? preference;

/// A unit a distance is shown or typed in.
enum DistanceInputUnit {
  m('m', 1),
  km('km', 1000),
  yd('yd', kMetersPerYard),
  mi('mi', kMetersPerMile);

  const DistanceInputUnit(this.symbol, this.meters);

  final String symbol;

  /// Meters in one of this unit.
  final double meters;

  /// Decimal places this unit is shown and typed with: whole meters and
  /// yards, hundredths of a kilometer or mile.
  int get decimals => this == m || this == yd ? 0 : 2;

  /// The system this unit belongs to, which a set written in it records.
  DistanceUnit get system => this == m || this == km ? DistanceUnit.metric : DistanceUnit.imperial;
}

/// The unit [meters] reads best in: under 1 km in meters, then kilometers;
/// under a mile in yards, then miles.
DistanceInputUnit distanceInputUnitFor(double meters, DistanceUnit unit) => switch (unit) {
      DistanceUnit.metric => meters < 1000 ? DistanceInputUnit.m : DistanceInputUnit.km,
      DistanceUnit.imperial => meters < kMetersPerMile ? DistanceInputUnit.yd : DistanceInputUnit.mi,
    };

/// [meters] in [unit], rounded the way it's shown ([DistanceInputUnit.decimals]).
double metersToInput(double meters, DistanceInputUnit unit) =>
    double.parse((meters / unit.meters).toStringAsFixed(unit.decimals));

/// The meters to store for [value] typed in [unit]. When [exactMeters] is the
/// stored value the field started from and [value] is still what it shows,
/// the exact meters are kept: a 500 m row edited by an imperial lifter, shown
/// as 547 yd, stays 500 m rather than becoming 500.18.
double metersFromInput(double value, DistanceInputUnit unit, {double? exactMeters}) {
  if (exactMeters != null && metersToInput(exactMeters, unit) == value) return exactMeters;
  return value * unit.meters;
}

String _trim(String fixed) {
  if (!fixed.contains('.')) return fixed;
  final trimmed = fixed.replaceFirst(RegExp(r'0+$'), '');
  return trimmed.endsWith('.') ? trimmed.substring(0, trimmed.length - 1) : trimmed;
}

/// Thousands separators for a whole number's digits: "1,500".
String _group(String digits) {
  final dot = digits.indexOf('.');
  final whole = dot < 0 ? digits : digits.substring(0, dot);
  final out = StringBuffer();
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) out.write(',');
    out.write(whole[i]);
  }
  return dot < 0 ? '$out' : '$out${digits.substring(dot)}';
}

/// [meters] as a number in [unit], without the unit: "500", "1.5", "547".
String _number(double meters, DistanceInputUnit unit) =>
    _group(_trim((meters / unit.meters).toStringAsFixed(unit.decimals)));

/// A distance stored in meters, in [unit] and scaled by size: "500 m",
/// "1.5 km", "44 yd", "3.11 mi".
String formatDistance(double meters, DistanceUnit unit) {
  final u = distanceInputUnitFor(meters, unit);
  return '${_number(meters, u)} ${u.symbol}';
}

/// A distance range, "500–600 m", or "800 m–1.2 km" when its ends read in
/// different units; one distance when [highMeters] is null or reads the same.
String formatDistanceRange(double lowMeters, double? highMeters, DistanceUnit unit) {
  if (highMeters == null) return formatDistance(lowMeters, unit);
  final lu = distanceInputUnitFor(lowMeters, unit);
  final hu = distanceInputUnitFor(highMeters, unit);
  final lo = _number(lowMeters, lu);
  final hi = _number(highMeters, hu);
  if (lu != hu) return '$lo ${lu.symbol}–$hi ${hu.symbol}';
  return lo == hi ? '$lo ${lu.symbol}' : '$lo–$hi ${lu.symbol}';
}

/// A distance being typed: its value in [input], switchable between meters
/// and kilometers (yards and miles), keeping the exact meters it started
/// from until the value shown is changed ([metersFromInput]).
class DistanceDraft {
  DistanceDraft(double? meters, DistanceUnit unit)
      : input = distanceInputUnitFor(meters ?? 0, unit),
        _exact = meters {
    value = meters == null ? 0 : metersToInput(meters, input);
  }

  DistanceInputUnit input;
  late double value;
  double? _exact;

  double get meters => metersFromInput(value, input, exactMeters: _exact);

  void set(double v) {
    if (v == value) return;
    value = v;
    _exact = null;
  }

  /// m ↔ km, yd ↔ mi, keeping the distance.
  void toggle() {
    final m = meters;
    input = other;
    _exact = m;
    value = metersToInput(m, input);
  }

  /// The unit [toggle] switches to.
  DistanceInputUnit get other => switch (input) {
        DistanceInputUnit.m => DistanceInputUnit.km,
        DistanceInputUnit.km => DistanceInputUnit.m,
        DistanceInputUnit.yd => DistanceInputUnit.mi,
        DistanceInputUnit.mi => DistanceInputUnit.yd,
      };

  /// "m · switch to km": the unit typed in, and the switch.
  String get toggleLabel => switch (input) {
        DistanceInputUnit.m => 'm · switch to km',
        DistanceInputUnit.km => 'km · switch to m',
        DistanceInputUnit.yd => 'yd · switch to mi',
        DistanceInputUnit.mi => 'mi · switch to yd',
      };

  /// The stepper's step in [input].
  double get step => switch (input) {
        DistanceInputUnit.m || DistanceInputUnit.yd => 50,
        DistanceInputUnit.km => 0.5,
        DistanceInputUnit.mi => 0.25,
      };
}
