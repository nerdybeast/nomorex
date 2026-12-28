import 'package:flutter_test/flutter_test.dart';
import 'package:nomorex/core/utils/one_rep_max_formula.dart';
import 'package:nomorex/core/utils/weight_converter.dart';
import 'package:nomorex/features/personal_bests/models/personal_best.dart';
import 'package:nomorex/features/personal_bests/utils/current_max.dart';
import 'package:nomorex/features/personal_bests/utils/lift_labels.dart';
import 'package:nomorex/features/personal_bests/utils/pr_records.dart';

PersonalBest _e(
  double lbs,
  int reps,
  DateTime date, {
  MaxKind kind = MaxKind.record,
  bool setsCurrentMax = true,
  DateTime? currentMaxOn,
  DateTime? savedAt,
}) =>
    PersonalBest(
      id: '$lbs x $reps ${kind.name} ${date.year}',
      userId: 'u1',
      exerciseId: 'e1',
      exerciseName: 'Back Squat',
      weightKg: lbsToKg(lbs),
      reps: reps,
      date: date,
      updatedAt: savedAt ?? date,
      kind: kind,
      setsCurrentMax: setsCurrentMax,
      currentMaxOn: currentMaxOn,
    );

void main() {
  final y24 = DateTime(2024);
  final y25 = DateTime(2025);
  final y26 = DateTime(2026);

  group('beatsPr', () {
    final pr = _e(315, 1, y25);

    test('more weight wins whatever the reps', () {
      expect(beatsPr(lbsToKg(320), 1, pr), isTrue);
      expect(beatsPr(lbsToKg(315), 2, _e(305, 2, y25)), isTrue);
    });

    test('an estimate over the PR is not a PR', () {
      expect(beatsPr(lbsToKg(310), 3, pr), isFalse);
    });

    test('the same weight wins on reps, whichever unit it was typed in', () {
      expect(beatsPr(142.9, 1, pr), isFalse);
      expect(beatsPr(142.9, 2, pr), isTrue);
    });

    test('anything beats no PR', () => expect(beatsPr(20, 12, null), isTrue));
  });

  group('prRecords', () {
    test('a current max over the all-time best is a record; a lower one is not', () {
      final entries = [
        _e(315, 1, y24),
        _e(265, 1, y25, kind: MaxKind.current),
        _e(320, 1, y26, kind: MaxKind.current),
      ];
      expect(prRecords(entries).map((e) => e.weightKg), [lbsToKg(315), lbsToKg(320)]);
    });

    test('an estimate never counts, however high', () {
      final entries = [_e(315, 1, y24), _e(400, 1, y25, kind: MaxKind.fromWorkout)];
      expect(allTimePr(entries)!.weightKg, lbsToKg(315));
    });

    test('an old PR entered later takes its place by date', () {
      final entries = [_e(315, 1, y26), _e(300, 1, y24, savedAt: DateTime(2026, 5)), _e(290, 1, y25)];
      expect(prRecords(entries).map((e) => e.date), [y24, y26]);
    });

    test('prOn counts only what was lifted by then', () {
      final entries = [_e(280, 1, y24), _e(315, 1, y26)];
      expect(prOn(y25, entries)!.date, y24);
      expect(prOn(DateTime(2023), entries), isNull);
    });
  });

  test('deleting a PR takes the "Still right?" copies with it, not other entries', () {
    final pr = _e(315, 1, y24);
    final copy = _e(315, 1, y25, kind: MaxKind.current);
    final other = _e(300, 1, y26, kind: MaxKind.current);
    expect(withRepeats(pr, [other, copy, pr]), [pr, copy]);
  });

  group('liftMaxes', () {
    const formula = OneRepMaxFormula.brzycki;

    test('a PR kept apart from the current max does not set it', () {
      final maxes = liftMaxes([
        _e(265, 1, y25, kind: MaxKind.current),
        _e(315, 1, y26, setsCurrentMax: false),
      ], formula)!;
      expect(maxes.max.kg, lbsToKg(265));
      expect(maxes.pr!.weightKg, lbsToKg(315));
      expect(maxes.isPr, isFalse);
    });

    test('an old PR used as the current max counts from the day it was used', () {
      final maxes = liftMaxes([
        _e(265, 1, y25, kind: MaxKind.current),
        _e(315, 1, DateTime(2019), currentMaxOn: y26),
      ], formula)!;
      expect(maxes.max.kg, lbsToKg(315));
      expect(maxes.entry.currentMaxDate, y26);
      expect(maxes.isPr, isTrue);
    });

    test('nothing that sets one means no current max', () {
      expect(liftMaxes([_e(315, 1, y26, setsCurrentMax: false)], formula), isNull);
    });
  });

  test('gain labels', () {
    final first = _e(305, 1, y24);
    expect(prGainLabel(first, null, 'lbs'), 'First PR');
    expect(prGainLabel(_e(315, 1, y25), first, 'both'), '+10 lbs');
    expect(prGainLabel(_e(305, 3, y25), first, 'lbs'), '+2 reps');
  });
}
