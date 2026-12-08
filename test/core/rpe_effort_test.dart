import 'package:flutter_test/flutter_test.dart';
import 'package:nomorex/core/utils/rpe.dart';

void main() {
  test('each reps-left answer is stored as 10 minus the reps left', () {
    expect([for (final n in kRepsLeftChoices) rpeForRepsLeft(n)], [10, 9, 8, 7]);
  });

  test('a stored RPE reads back as its answer', () {
    expect([10.0, 9.0, 8.0, 7.0].map(repsLeftForRpe), [0, 1, 2, 3]);
    expect(repsLeftForRpe(null), isNull);
  });

  test('an RPE with no exact answer reads as the nearest, a tie as the harder one', () {
    expect(repsLeftForRpe(9.5), 0);
    expect(repsLeftForRpe(8.5), 1);
    expect(repsLeftForRpe(7.5), 2);
    // 7 or easier is 3+.
    expect(repsLeftForRpe(6), 3);
    expect(repsLeftForRpe(1), 3);
  });

  test('labels and the teaching line', () {
    expect(kRepsLeftChoices.map(repsLeftChoiceLabel), ['None', '1', '2', '3+']);
    expect(repsLeftLine(0), 'Nothing left · RPE 10');
    expect(repsLeftLine(3), '3 or more · RPE 7 or easier');
  });
}
