import 'package:flutter_test/flutter_test.dart';
import 'package:nomorex/core/utils/exercise_name.dart';
import 'package:nomorex/features/ai/models/ai_import_result.dart';
import 'package:nomorex/features/exercises/models/exercise.dart';
import 'package:nomorex/shared/models/set_measure.dart';

import 'ai_import_review_fixtures.dart';

void main() {
  group('AiImportResult', () {
    test('reads a workout', () {
      final r = AiImportResult.fromJson(workoutResult());
      expect(r.isProgram, isFalse);
      expect(r.title, 'Lower body A');
      expect(r.handwritten, isTrue);
      expect(r.exercises.map((e) => e.name), ['Front Squat', 'Romanian Deadlift', 'Bench', '2 Hang Clean + 1 Jerk']);
      expect(r.unstructured.single.originalText, 'Walking lunge 3 x 12 light by feel');
      final combo = r.exercises.last.sets.single;
      expect(combo.reps, isNull);
      expect(combo.unreadable, ['reps']);
    });

    test('reads an open set, which needs no unit', () {
      final rdl = AiImportResult.fromJson(workoutResult()).exercises.elementAt(1);
      final open = rdl.sets.last;
      expect(open.openLoad, isTrue);
      expect((open.sets, open.reps, open.weight, open.percent), (2, 10, null, null));
      expect(open.note, 'light by feel');
      expect(open.needsUnit, isFalse);
      expect(rdl.sets.first.openLoad, isFalse);
    });

    test('needs a unit only for an absolute weight printed without one', () {
      expect(AiImportResult.fromJson(workoutResult()).needsUnit, isTrue);
      expect(AiImportResult.fromJson(programResult()).needsUnit, isFalse, reason: 'all percentages');
    });

    test('lists each name to check once, counting basis lifts', () {
      final toCheck = AiImportResult.fromJson(workoutResult()).exercisesToCheck;
      expect(toCheck.map((c) => (c.name, c.occurrences)), [('2 Hang Clean + 1 Jerk', 2), ('Bench', 1)]);
      expect(toCheck.last.match?.name, 'Bench Press');
    });

    test('counts a name across a program\'s weeks', () {
      final toCheck = AiImportResult.fromJson(programResult(weeks: 3)).exercisesToCheck;
      expect(toCheck.single.name, 'Pause squat');
      expect(toCheck.single.occurrences, 3);
    });
  });

  group('buildReviewedPayload', () {
    test('carries the description as edited, and none when cleared', () {
      final raw = {...workoutResult(), 'description': 'From the sheet.'};
      expect(AiImportResult.fromJson(raw).description, 'From the sheet.');
      expect(
        buildReviewedPayload(raw, title: 'x', description: ' Edited. ', fixes: const {}, unit: 'kg')['description'],
        'Edited.',
      );
      expect(buildReviewedPayload(raw, title: 'x', description: '', fixes: const {}, unit: 'kg')['description'], isNull);
      expect(
        buildReviewedPayload(raw, title: 'x', fixes: const {}, unit: 'kg')['description'],
        'From the sheet.',
        reason: 'no edit leaves the stored one',
      );
    });

    Map<String, dynamic> exerciseNamed(Map<String, dynamic> payload, String name, {int week = 0, int day = 0}) =>
        ((payload['weeks'] as List)[week]['days'] as List)[day]['exercises'].firstWhere((e) => e['name'] == name)
            as Map<String, dynamic>;

    test('converts each absolute load to weightKg, keeping a printed unit', () {
      final out = buildReviewedPayload(workoutResult(), title: 'x', fixes: const {}, unit: 'kg');
      final rdl = exerciseNamed(out, 'Romanian Deadlift')['sets'][0] as Map;
      expect(rdl['weightKg'], 100);
      expect(rdl.containsKey('weight'), isFalse);
      expect(rdl.containsKey('unit'), isFalse);

      final bench = exerciseNamed(out, 'Bench')['sets'][0] as Map;
      expect(bench['weightKg'], 102.058, reason: 'printed lb stays lb even though the choice was kg');
    });

    test('applies the chosen unit to unlabelled weights', () {
      final out = buildReviewedPayload(workoutResult(), title: 'x', fixes: const {}, unit: 'lb');
      expect(exerciseNamed(out, 'Romanian Deadlift')['sets'][0]['weightKg'], 45.359);
    });

    test('refuses an unlabelled weight with no unit chosen', () {
      expect(() => buildReviewedPayload(workoutResult(), title: 'x', fixes: const {}), throwsStateError);
    });

    test('passes an open set through with its marker and no load', () {
      final out = buildReviewedPayload(workoutResult(), title: 'x', fixes: const {}, unit: 'kg');
      final open = exerciseNamed(out, 'Romanian Deadlift')['sets'][1] as Map;
      expect(open, {'sets': 2, 'reps': 10, 'openLoad': true, 'note': 'light by feel'});
    });

    test('leaves percentage sets alone', () {
      final out = buildReviewedPayload(programResult(), title: 'x', fixes: const {});
      final set = exerciseNamed(out, 'Back Squat')['sets'][0] as Map;
      expect(set, {'sets': 5, 'reps': 5, 'percent': 70});
    });

    test('a fix applies to every occurrence, including basis lifts', () {
      const custom = CreateCustomExercise('Hang Clean + Jerk complex');
      final out = buildReviewedPayload(
        workoutResult(),
        title: 'x',
        fixes: {
          normalizeExerciseName('2 hang clean + 1 jerk'): custom,
          normalizeExerciseName('Bench'): const UseExistingExercise(
            Exercise(id: 'ex-bp', name: 'Bench Press', isPredefined: true),
          ),
        },
        unit: 'kg',
      );
      final exercises = (out['weeks'] as List)[0]['days'][0]['exercises'] as List;
      final combo = exercises[3] as Map;
      expect(combo['name'], 'Hang Clean + Jerk complex');
      expect(combo['match'], isNull);
      expect(combo['notes'], 'Combination: 2 hang cleans then 1 jerk', reason: 'the rest is untouched');
      expect(exercises[0]['sets'][0]['basisExercise'], {'name': 'Hang Clean + Jerk complex', 'match': null});
      expect(exercises[2]['match'], {'exerciseId': 'ex-bp', 'name': 'Bench Press', 'confidence': 'exact'});
    });

    test('a fix reaches every week of a program', () {
      final out = buildReviewedPayload(
        programResult(weeks: 3),
        title: 'x',
        fixes: {
          'pause squat': const UseExistingExercise(Exercise(id: 'ex-bs', name: 'Back Squat', isPredefined: true)),
        },
      );
      for (var w = 0; w < 3; w++) {
        expect(exerciseNamed(out, 'Pause squat', week: w)['match']['exerciseId'], 'ex-bs');
      }
      expect((out['weeks'] as List)[0]['days'][1]['isRestDay'], isTrue, reason: 'rest days are kept');
    });

    test('a blank title leaves the server to name it', () {
      expect(buildReviewedPayload(programResult(), title: '  ', fixes: const {})['title'], isNull);
      expect(buildReviewedPayload(programResult(), title: ' Mine ', fixes: const {})['title'], 'Mine');
    });

    test('keeps fields it doesn\'t know about', () {
      final out = buildReviewedPayload(workoutResult(), title: 'x', fixes: const {}, unit: 'kg');
      expect(out['unstructured'], workoutResult()['unstructured']);
      expect(out['schemaVersion'], 1);
    });
  });

  group('sessions (import schema 2)', () {
    Map<String, dynamic> split() => {
      'schemaVersion': 2,
      'type': 'program',
      'weeks': [
        {
          'days': [
            {
              'weekday': 'monday',
              'isRestDay': false,
              'sessions': [
                {
                  'title': 'AM',
                  'notes': 'Fasted',
                  'exercises': [
                    {
                      'name': 'Bench',
                      'match': null,
                      'sets': [
                        {'reps': 5, 'weight': 225, 'unit': 'lb'},
                      ],
                    },
                  ],
                },
                {
                  'exercises': [
                    {
                      'name': 'Front Squat',
                      'match': {'exerciseId': 'ex-fs', 'name': 'Front Squat', 'confidence': 'exact'},
                      'sets': [
                        {'reps': 3, 'percent': 80},
                      ],
                    },
                  ],
                },
              ],
            },
          ],
        },
      ],
      'unstructured': <Map<String, dynamic>>[],
    };

    test('a day reads its sessions, and its exercises across them', () {
      final day = AiImportResult.fromJson(split()).days.single;
      expect(day.sessions.map((s) => s.label(day.sessions.indexOf(s))), ['AM', 'Session 2']);
      expect(day.sessions.first.notes, 'Fasted');
      expect(day.exercises.map((e) => e.name), ['Bench', 'Front Squat']);
    });

    test('a schema 1 day is one session', () {
      final day = AiImportResult.fromJson(workoutResult()).days.single;
      expect(day.sessions, hasLength(1));
      expect(day.exercises, hasLength(4));
    });

    test('the reviewed payload keeps the sessions, with fixes and kg loads inside them', () {
      final out = buildReviewedPayload(
        split(),
        title: 'x',
        fixes: {
          normalizeExerciseName('Bench'): const UseExistingExercise(
            Exercise(id: 'ex-bp', name: 'Bench Press', isPredefined: true),
          ),
        },
      );
      final day = (out['weeks'] as List)[0]['days'][0] as Map;
      expect(day.containsKey('exercises'), isFalse);
      final sessions = day['sessions'] as List;
      expect(sessions.map((s) => s['title']), ['AM', null]);
      expect(sessions[0]['notes'], 'Fasted');
      final bench = sessions[0]['exercises'][0] as Map;
      expect(bench['match']['exerciseId'], 'ex-bp');
      expect(bench['sets'][0]['weightKg'], 102.058);
      expect(sessions[1]['exercises'][0]['sets'][0]['percent'], 80);
    });
  });

  group('set measures (import schema 3)', () {
    test('reads measure, amount, score and no load, keyed by place', () {
      final r = AiImportResult.fromJson(conditioningResult());
      final bike = r.exercises.first.sets.single;
      expect(bike.measure, SetMeasure.calories);
      expect(bike.amount, 15);
      expect(bike.noLoad, isTrue);
      expect(bike.key, '0.0.0.0.0');
      final row = r.exercises.elementAt(1).sets.single;
      expect(row.score, SetMeasure.time);
      expect(row.key, '0.0.0.1.0');
    });

    test('a result from before schema 3 reads as reps, keyed as session 0', () {
      final r = AiImportResult.fromJson(workoutResult());
      final set = r.exercises.first.sets.first;
      expect(set.measure, SetMeasure.reps);
      expect(set.noLoad, isFalse);
      expect(set.key, '0.0.0.0.0');
    });

    test('a measure fix replaces reps with an amount and keeps a read load', () {
      final fix = const SetMeasureFix(measure: SetMeasure.distance, amount: 40, noLoad: true);
      expect(
        fix.applyTo({'sets': 3, 'reps': 40, 'weight': 32, 'unit': 'kg', 'unreadable': ['reps', 'rpe']}),
        {'sets': 3, 'weight': 32, 'unit': 'kg', 'unreadable': ['rpe'], 'measure': 'distance', 'amount': 40.0},
      );
    });

    test('a fix back to reps drops the amount and score', () {
      final fix = const SetMeasureFix(measure: SetMeasure.reps, amount: 10);
      expect(
        fix.applyTo({'sets': 2, 'measure': 'time', 'amount': 60, 'score': 'reps', 'noLoad': true}),
        {'sets': 2, 'reps': 10, 'openLoad': true},
      );
    });

    test('buildReviewedPayload applies a fix only to its own set, in a schema 1 day too', () {
      final out = buildReviewedPayload(
        workoutResult(),
        title: 'x',
        fixes: const {},
        unit: 'kg',
        setFixes: const {'0.0.0.0.0': SetMeasureFix(measure: SetMeasure.time, amount: 45, noLoad: true)},
      );
      final exercises = out['weeks'][0]['days'][0]['exercises'] as List;
      final first = exercises[0]['sets'][0] as Map;
      expect(first['measure'], 'time');
      expect(first['amount'], 45.0);
      expect(first.containsKey('reps'), isFalse);
      expect((exercises[0]['sets'] as List).skip(1).every((s) => (s as Map)['measure'] == null), isTrue);
    });
  });
}
