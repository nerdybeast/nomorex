import 'package:flutter_test/flutter_test.dart';
import 'package:nomorex/core/utils/one_rep_max_formula.dart';
import 'package:nomorex/features/personal_bests/models/personal_best.dart';
import 'package:nomorex/features/personal_bests/utils/progression_points.dart';

PersonalBest _pr(
  double weightKg,
  int reps,
  DateTime date, {
  MaxKind kind = MaxKind.record,
  bool setsCurrentMax = true,
  DateTime? currentMaxOn,
}) =>
    PersonalBest(
      id: '$weightKg-$reps-$date',
      userId: 'u1',
      exerciseId: 'e1',
      exerciseName: 'Back Squat',
      weightKg: weightKg,
      reps: reps,
      date: date,
      updatedAt: date,
      kind: kind,
      setsCurrentMax: setsCurrentMax,
      currentMaxOn: currentMaxOn,
    );

const _formula = OneRepMaxFormula.brzycki;
final _jan = DateTime(2026, 1, 1);
final _feb = DateTime(2026, 2, 1);
final _mar = DateTime(2026, 3, 1);
final _apr = DateTime(2026, 4, 1);

void main() {
  test('PR steps only go up, oldest first, by weight lifted', () {
    final steps = prSteps([_pr(110, 3, _mar), _pr(100, 1, _jan), _pr(95, 1, _feb)]);

    expect(steps, [(date: _jan, kg: 100.0), (date: _mar, kg: 110.0)]);
  });

  test('more reps at the same weight is not a step', () {
    expect(prSteps([_pr(100, 1, _jan), _pr(100, 2, _feb)]), [(date: _jan, kg: 100.0)]);
  });

  test('current max steps follow the current max down and estimate reps', () {
    final steps = currentMaxSteps([
      _pr(120, 1, _jan),
      _pr(100, 10, _feb, kind: MaxKind.current),
      _pr(60, 15, _mar),
    ], _formula);

    expect(steps.map((s) => s.date), [_jan, _feb]);
    expect(steps.last.kg, closeTo(133.4, 0.1));
  });

  test('a PR kept apart is left out, and an old one counts from when it was used', () {
    final steps = currentMaxSteps([
      _pr(100, 1, _jan, kind: MaxKind.current),
      _pr(130, 1, _feb, setsCurrentMax: false),
      _pr(120, 1, DateTime(2020), currentMaxOn: _mar),
    ], _formula);

    expect(steps, [(date: _jan, kg: 100.0), (date: _mar, kg: 120.0)]);
  });

  test('the current max is drawn only where it is not the PR', () {
    final entries = [
      _pr(120, 1, _jan),
      _pr(100, 1, _feb, kind: MaxKind.current),
      _pr(130, 1, _mar),
    ];
    final lines = currentMaxLines(currentMaxSteps(entries, _formula), prSteps(entries), _apr);

    expect(lines, [
      [
        (date: _feb, kg: 120.0),
        (date: _feb, kg: 100.0),
        (date: _mar, kg: 100.0),
        (date: _mar, kg: 130.0),
      ],
    ]);
  });

  test('nothing to draw when the current max is always the PR', () {
    final entries = [_pr(100, 1, _jan), _pr(110, 1, _feb)];
    expect(currentMaxLines(currentMaxSteps(entries, _formula), prSteps(entries), _apr), isEmpty);
  });
}
