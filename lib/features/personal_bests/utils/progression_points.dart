import '../../../core/utils/one_rep_max_formula.dart';
import '../models/personal_best.dart';
import 'current_max.dart';
import 'pr_records.dart';
import 'recent_prs.dart';

/// One step on a lift's graph: the weight that holds from [date] on.
typedef ProgressionPoint = ({DateTime date, double kg});

bool _same(double a, double b) => (a - b).abs() < kSameLiftToleranceKg;

/// Keeps the last step of each day, and drops steps that don't change the
/// weight.
List<ProgressionPoint> _steps(Iterable<ProgressionPoint> points) {
  final out = <ProgressionPoint>[];
  for (final p in points) {
    if (out.isNotEmpty && out.last.date == p.date) out.removeLast();
    if (out.isNotEmpty && _same(out.last.kg, p.kg)) continue;
    out.add(p);
  }
  return out;
}

/// The all-time PR over time, oldest first. It only ever goes up. The same
/// weight for more reps is a PR but not a step: the graph is of weight.
List<ProgressionPoint> prSteps(List<PersonalBest> entries) =>
    _steps([for (final e in prRecords(entries)) (date: e.date, kg: e.weightKg)]);

/// The current max over time, oldest first: what percentages were worked out
/// from, estimates included.
List<ProgressionPoint> currentMaxSteps(List<PersonalBest> entries, OneRepMaxFormula formula) {
  final sorted = entries.where((e) => e.setsCurrentMax).toList()..sort((a, b) => compareByCurrentMax(b, a));
  return _steps([
    for (final e in sorted)
      if (oneRepMaxOf(e.weightKg, e.reps, formula) case final max?) (date: e.currentMaxDate, kg: max.kg),
  ]);
}

/// The stretches of the current max worth drawing, up to [end]: where it
/// isn't the PR, each as the corners of a stepped line. Where the two agree
/// the PR's line says it already.
List<List<ProgressionPoint>> currentMaxLines(
  List<ProgressionPoint> current,
  List<ProgressionPoint> prs,
  DateTime end,
) {
  double? at(List<ProgressionPoint> steps, DateTime date) {
    double? kg;
    for (final s in steps) {
      if (s.date.isAfter(date)) break;
      kg = s.kg;
    }
    return kg;
  }

  final dates = {for (final s in current) s.date, for (final s in prs) s.date}.toList()..sort();
  final lines = <List<ProgressionPoint>>[];
  List<ProgressionPoint>? open;
  double? before;
  for (var i = 0; i < dates.length; i++) {
    final from = dates[i];
    final kg = at(current, from);
    if (kg == null) continue;
    final pr = at(prs, from);
    final differs = pr == null || !_same(kg, pr);
    if (differs) {
      if (open == null) {
        // Starts where it left the PR, so a drop reads as a drop.
        open = [if (before != null && !_same(before, kg)) (date: from, kg: before)];
        lines.add(open);
      }
      open
        ..add((date: from, kg: kg))
        ..add((date: i + 1 < dates.length ? dates[i + 1] : end, kg: kg));
    } else if (open != null) {
      open.add((date: from, kg: kg));
      open = null;
    }
    before = kg;
  }
  return lines;
}
