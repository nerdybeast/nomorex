import 'package:flutter_test/flutter_test.dart';
import 'package:nomorex/core/utils/distance_converter.dart';

void main() {
  group('formatDistance scales by size', () {
    test('metric: meters under 1 km, then kilometers', () {
      expect(formatDistance(40, DistanceUnit.metric), '40 m');
      expect(formatDistance(500, DistanceUnit.metric), '500 m');
      expect(formatDistance(999, DistanceUnit.metric), '999 m');
      expect(formatDistance(1000, DistanceUnit.metric), '1 km');
      expect(formatDistance(1500, DistanceUnit.metric), '1.5 km');
      expect(formatDistance(21097.5, DistanceUnit.metric), '21.1 km');
    });

    test('imperial: yards under a mile, then miles', () {
      expect(formatDistance(40, DistanceUnit.imperial), '44 yd');
      expect(formatDistance(500, DistanceUnit.imperial), '547 yd');
      expect(formatDistance(kMetersPerMile, DistanceUnit.imperial), '1 mi');
      expect(formatDistance(5000, DistanceUnit.imperial), '3.11 mi');
    });

    test('yards get thousands separators', () {
      expect(formatDistance(1500, DistanceUnit.imperial), '1,640 yd');
    });
  });

  group('formatDistanceRange', () {
    test('one unit for both ends', () => expect(formatDistanceRange(500, 600, DistanceUnit.metric), '500–600 m'));
    test('each end in its own unit when they differ',
        () => expect(formatDistanceRange(800, 1200, DistanceUnit.metric), '800 m–1.2 km'));
    test('a single distance when there is no top', () => expect(formatDistanceRange(500, null, DistanceUnit.metric), '500 m'));
    test('ends that read the same show once', () => expect(formatDistanceRange(500, 500.2, DistanceUnit.metric), '500 m'));
  });

  group('exact meters round-trip through input', () {
    test('an untouched value keeps its exact meters in another unit', () {
      const meters = 500.0;
      final shown = metersToInput(meters, DistanceInputUnit.yd);
      expect(shown, 547);
      expect(metersFromInput(shown, DistanceInputUnit.yd, exactMeters: meters), meters);
    });

    test('a mile typed as 1 mi is stored as exactly a mile', () {
      expect(metersFromInput(1, DistanceInputUnit.mi), kMetersPerMile);
    });

    test('a changed value is converted from what was typed', () {
      expect(metersFromInput(600, DistanceInputUnit.yd, exactMeters: 500), closeTo(548.64, 1e-9));
    });

    test('km keeps hundredths', () => expect(metersToInput(1234, DistanceInputUnit.km), 1.23));
  });

  group('units', () {
    test('an unknown stored unit reads as metric', () {
      expect(DistanceUnit.fromDb('furlongs'), DistanceUnit.metric);
      expect(DistanceUnit.fromDb('imperial'), DistanceUnit.imperial);
      expect(DistanceUnit.tryFromDb(null), isNull);
    });

    test("an exercise's own unit wins over the lifter's", () {
      expect(distanceUnitFor(DistanceUnit.metric, DistanceUnit.imperial), DistanceUnit.metric);
      expect(distanceUnitFor(null, DistanceUnit.imperial), DistanceUnit.imperial);
    });
  });
}
