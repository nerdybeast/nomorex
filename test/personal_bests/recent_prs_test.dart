import 'package:flutter_test/flutter_test.dart';
import 'package:nomorex/features/personal_bests/models/personal_best.dart';
import 'package:nomorex/features/personal_bests/utils/recent_prs.dart';

PersonalBest _pr(
  String id,
  String exerciseId,
  DateTime date, {
  DateTime? savedAt,
  double weightKg = 100,
  MaxKind kind = MaxKind.record,
}) =>
    PersonalBest(
      id: id,
      userId: 'u1',
      exerciseId: exerciseId,
      exerciseName: exerciseId,
      weightKg: weightKg,
      kind: kind,
      reps: 1,
      date: date,
      updatedAt: savedAt ?? date,
    );

void main() {
  test("lists each lift's all-time PR, not its latest entry", () {
    final prs = recentPrs([
      _pr('pr', 'clean', DateTime(2022, 10, 19), weightKg: 120, savedAt: DateTime(2026, 11, 2)),
      _pr('current', 'clean', DateTime(2026, 11, 1), weightKg: 100, kind: MaxKind.current),
    ]);

    expect(prs.map((p) => p.id), ['pr']);
  });

  test('orders lifts by when each PR was set, not saved', () {
    final prs = recentPrs([
      _pr('squat', 'squat', DateTime(2026, 3, 1), savedAt: DateTime(2026, 11, 2)),
      _pr('clean', 'clean', DateTime(2026, 10, 1)),
      _pr('row', 'row', DateTime(2026, 6, 1)),
    ]);

    expect(prs.map((p) => p.id), ['clean', 'row', 'squat']);
  });

  test('a lift with only an estimate has no PR to list', () {
    expect(recentPrs([_pr('est', 'squat', DateTime(2026, 3, 1), kind: MaxKind.fromWorkout)]), isEmpty);
  });
}
