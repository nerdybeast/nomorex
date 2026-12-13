/// Durations are stored in seconds (`target_amount` on a time set,
/// `actual_duration_s`) and read as a clock: "0:45", "1:30", "1:02:00".
library;

String _seconds(double s) {
  final whole = s.truncate();
  final frac = s - whole;
  final ss = whole.toString().padLeft(2, '0');
  if (frac.abs() < 0.05) return ss;
  // A tenth of a second at most, for a sprint's "0:10.5".
  return '$ss.${(frac * 10).round().clamp(1, 9)}';
}

/// The widest time a stepper keeps room for: up to 24 hours as "hh:mm:ss",
/// so the field doesn't widen once a time passes an hour.
const kSetTimeWidthSample = '00:00:00';

/// [seconds] as "m:ss" under an hour, "h:mm:ss" from an hour.
String formatSetTime(double seconds) {
  final total = seconds < 0 ? 0.0 : seconds;
  final hours = total ~/ 3600;
  final minutes = (total % 3600) ~/ 60;
  final rest = total - hours * 3600 - minutes * 60;
  if (hours > 0) return '$hours:${minutes.toString().padLeft(2, '0')}:${_seconds(rest)}';
  return '$minutes:${_seconds(rest)}';
}

/// A time range, "1:00–1:30", or one time when [highSeconds] is null or
/// reads the same.
String formatSetTimeRange(double lowSeconds, double? highSeconds) {
  final lo = formatSetTime(lowSeconds);
  if (highSeconds == null) return lo;
  final hi = formatSetTime(highSeconds);
  return lo == hi ? lo : '$lo–$hi';
}

/// Seconds from what the lifter typed: "90" (seconds), "1:30", "1:02:00",
/// "0:10.5". Null when it isn't a time, so a half-typed "1:" is left alone.
double? parseSetTime(String text) {
  final parts = text.trim().split(':');
  if (parts.isEmpty || parts.length > 3 || parts.any((p) => p.isEmpty)) return null;
  final nums = <double>[];
  for (final p in parts) {
    final n = double.tryParse(p);
    if (n == null || n < 0) return null;
    nums.add(n);
  }
  // Minutes and seconds after the first part must fit their place.
  for (var i = 1; i < nums.length; i++) {
    if (nums[i] >= 60) return null;
  }
  var total = 0.0;
  for (final n in nums) {
    total = total * 60 + n;
  }
  return total;
}
