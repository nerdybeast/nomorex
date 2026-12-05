import 'package:flutter_test/flutter_test.dart';
import 'package:nomorex/core/utils/set_time_format.dart';

void main() {
  group('formatSetTime', () {
    test('m:ss under an hour', () {
      expect(formatSetTime(45), '0:45');
      expect(formatSetTime(60), '1:00');
      expect(formatSetTime(90), '1:30');
      expect(formatSetTime(3599), '59:59');
    });
    test('h:mm:ss from an hour', () {
      expect(formatSetTime(3600), '1:00:00');
      expect(formatSetTime(3720), '1:02:00');
    });
    test('tenths of a second when there are any', () => expect(formatSetTime(10.5), '0:10.5'));
    test('a range, or one time when the ends match', () {
      expect(formatSetTimeRange(60, 90), '1:00–1:30');
      expect(formatSetTimeRange(60, null), '1:00');
      expect(formatSetTimeRange(60, 60), '1:00');
    });
  });

  group('parseSetTime', () {
    test('reads plain seconds and clock times', () {
      expect(parseSetTime('90'), 90);
      expect(parseSetTime('1:30'), 90);
      expect(parseSetTime('1:02:00'), 3720);
      expect(parseSetTime(' 0:10.5 '), 10.5);
    });
    test('leaves text that is not a time yet', () {
      expect(parseSetTime('1:'), isNull);
      expect(parseSetTime('1:75'), isNull);
      expect(parseSetTime('a'), isNull);
      expect(parseSetTime('1:2:3:4'), isNull);
    });
    test('round-trips what it formats', () {
      for (final s in [5.0, 45, 90, 3600, 3725]) {
        expect(parseSetTime(formatSetTime(s.toDouble())), s);
      }
    });
  });
}
