import 'package:flutter_test/flutter_test.dart';
import 'package:nomorex/core/utils/one_rep_max_formula.dart';
import 'package:nomorex/core/utils/weight_converter.dart';
import 'package:nomorex/features/ai/models/ai_import_result.dart';
import 'package:nomorex/features/ai/models/pr_import_result.dart';
import 'package:nomorex/features/exercises/models/exercise.dart';
import 'package:nomorex/features/personal_bests/models/personal_best.dart';

import '../personal_bests/fake_personal_bests.dart';

const _squat = Exercise(id: 'squat', name: 'Back Squat', isPredefined: true);
const _front = Exercise(id: 'front', name: 'Front Squat', isPredefined: true);
final _today = DateTime(2026, 12, 27, 15);

Map<String, dynamic> _pr(String name, num weight, {String? unit = 'kg', Map<String, dynamic> rest = const {}}) => {
  'name': name,
  'match': null,
  'weight': weight,
  'unit': ?unit,
  'reps': 1,
  ...rest,
};

List<ReviewedPr> _review(
  List<Map<String, dynamic>> prs, {
  List<PersonalBest> saved = const [],
  Map<int, PrEdit> edits = const {},
  Map<int, bool> ticks = const {},
  String? unit,
  bool? monthFirst,
  DateTime? undatedAs,
}) => reviewPrs(
  PrImportResult.fromJson({'type': 'prs', 'prs': prs}),
  catalog: const [_squat, _front],
  saved: saved,
  today: _today,
  edits: edits,
  ticks: ticks,
  unit: unit,
  monthFirst: monthFirst,
  undatedAs: undatedAs,
);

void main() {
  test('a lift is found by its match, then its name, and is otherwise a new one', () {
    final prs = _review([
      _pr('FS', 100, rest: {
        'match': {'exerciseId': 'front', 'name': 'Front Squat', 'confidence': 'high'},
      }),
      _pr(' back  SQUAT ', 100),
      _pr('BTN Jerk', 80),
    ], edits: {2: const PrEdit(exercise: CreateCustomExercise('Jerk Behind Neck'))});
    expect(prs.map((p) => p.name), ['Front Squat', 'Back Squat', 'Jerk Behind Neck']);
    expect(prs.map((p) => p.exercise?.id), ['front', 'squat', null]);
  });

  test('a weight with no unit waits for the answer, and an edited unit wins', () {
    final raw = [_pr('Back Squat', 225, unit: null), _pr('Back Squat', 100)];
    expect(_review(raw).map((p) => p.weightKg), [null, 100]);
    expect(_review(raw, unit: 'lb').map((p) => p.weightKg), [closeTo(lbsToKg(225), .001), 100]);
    expect(_review(raw, edits: {1: const PrEdit(unit: 'lb')}).last.weightKg, closeTo(lbsToKg(100), .001));
  });

  test('dates: as read, settled by one answer, set together, or today', () {
    final raw = [
      _pr('Back Squat', 1, rest: {'date': '2024-08-01', 'dateText': 'Aug 2024', 'dateApproximate': true}),
      _pr('Back Squat', 2, rest: {
        'dateText': '3/4/24',
        'dateOptions': {'mdy': '2024-03-04', 'dmy': '2024-04-03'},
      }),
      _pr('Back Squat', 3),
      _pr('Back Squat', 4, rest: {'date': '2062-01-01'}),
    ];
    final open = _review(raw);
    expect(open.map((p) => p.dateState), [
      PrDateState.known,
      PrDateState.ambiguous,
      PrDateState.missing,
      PrDateState.missing,
    ]);
    final done = _review(raw, monthFirst: false, undatedAs: DateTime(2025, 3, 9));
    expect(done.map((p) => p.date), [
      DateTime(2024, 8),
      DateTime(2024, 4, 3),
      DateTime(2025, 3, 9),
      DateTime(2025, 3, 9),
    ]);
  });

  test('a PR already saved starts unticked, and an undated one matches any day', () {
    final saved = [squatEntry('a', 142.9, DateTime(2025, 6, 13))];
    final raw = [
      _pr('Back Squat', 315, unit: 'lb', rest: {'date': '2025-06-13'}),
      _pr('Back Squat', 315, unit: 'lb', rest: {'date': '2024-06-13'}),
      _pr('Back Squat', 315, unit: 'lb'),
    ];
    expect(_review(raw, saved: saved).map((p) => p.included), [false, true, false]);
    expect(_review(raw, saved: saved, ticks: {0: true, 1: false}).map((p) => p.included), [true, false, false]);
    // An estimate isn't a PR they have.
    final estimate = [squatEntry('a', 142.9, DateTime(2025, 6, 13), kind: MaxKind.fromWorkout)];
    expect(_review(raw, saved: estimate).first.alreadySaved, isFalse);
  });

  group('current maxes', () {
    List<CurrentMaxChoice> choices(List<ReviewedPr> prs, List<PersonalBest> saved) =>
        currentMaxChoices(prs, saved: saved, formula: OneRepMaxFormula.brzycki, today: _today);

    test('only a lift that has one is asked about, with its newest PR', () {
      final saved = [squatEntry('a', 150, DateTime(2026, 1, 1), kind: MaxKind.current)];
      final prs = _review([
        _pr('Back Squat', 200, rest: {'date': '2020-01-01'}),
        _pr('Back Squat', 170, rest: {'date': '2025-01-01'}),
        _pr('Back Squat', 90, rest: {'date': '2025-06-01', 'reps': 15}),
        _pr('Front Squat', 120),
      ], saved: saved);
      final choice = choices(prs, saved).single;
      expect((choice.exercise.id, choice.current.kg, choice.imported.kg), ('squat', 150, 170));
    });

    test('nothing to ask when the numbers are the same or the PR is unticked', () {
      final saved = [squatEntry('a', 150, DateTime(2026, 1, 1), kind: MaxKind.current)];
      expect(choices(_review([_pr('Back Squat', 150, rest: {'date': '2020-01-01'})], saved: saved), saved), isEmpty);
      expect(choices(_review([_pr('Back Squat', 170)], saved: saved, ticks: {0: false}), saved), isEmpty);
    });
  });

  test('the payload holds the ticked PRs in kg, undated ones without a date', () {
    final prs = _review([
      _pr('Back Squat', 100, rest: {'date': '2024-08-01', 'note': 'with belt'}),
      _pr('BTN Jerk', 80),
      _pr('Front Squat', 90),
    ], ticks: {2: false});
    expect(buildPrPayload(prs, asCurrentMax: {0}), {
      'type': 'prs',
      'prs': [
        {
          'name': 'Back Squat',
          'match': {'exerciseId': 'squat', 'name': 'Back Squat', 'confidence': 'exact'},
          'weightKg': 100.0,
          'reps': 1,
          'date': '2024-08-01',
          'note': 'with belt',
          'useAsCurrentMax': true,
        },
        {'name': 'BTN Jerk', 'match': null, 'weightKg': 80.0, 'reps': 1},
      ],
    });
  });
}
