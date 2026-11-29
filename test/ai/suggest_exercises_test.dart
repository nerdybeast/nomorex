import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:genkit/genkit.dart';
import 'package:nomorex/features/ai/core/ai_task.dart';
import 'package:nomorex/features/ai/core/genkit_provider.dart';
import 'package:nomorex/features/ai/core/model_router_provider.dart';
import 'package:nomorex/features/ai/utils/suggest_exercises.dart';
import 'package:nomorex/features/exercises/models/exercise.dart';
import 'package:nomorex/features/exercises/providers/exercises_provider.dart';
import 'package:nomorex/features/exercises/providers/recent_exercises_provider.dart';
import 'package:nomorex/features/exercises/widgets/exercise_picker_sheet.dart';
import 'package:nomorex/features/profile/providers/profile_provider.dart';
import 'package:nomorex/features/workouts/models/workout.dart';
import 'package:nomorex/features/workouts/models/workout_exercise.dart';
import 'package:nomorex/features/workouts/models/workout_set.dart';
import 'package:nomorex/features/workouts/providers/workout_detail_provider.dart';
import 'package:nomorex/features/workouts/screens/edit_workout_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/ai_fakes.dart';

class _Catalog extends ExercisesNotifier {
  @override
  Future<List<Exercise>> build() async => _catalog;
}

class _Detail extends WorkoutDetailNotifier {
  @override
  Future<Workout> build(String workoutId) async => Workout(
    id: 'w1',
    userId: 'u1',
    title: 'Pulls',
    date: DateTime(2026, 11, 28),
    updatedAt: DateTime(2026, 11, 28),
    workoutGroupId: 'g1',
    exercises: [
      WorkoutExercise(
        id: 'we1',
        workoutId: 'w1',
        exerciseId: 'e1',
        exerciseName: 'Clean Pull',
        position: 0,
        sets: [
          for (var i = 0; i < 4; i++)
            WorkoutSet(id: 's$i', workoutExerciseId: 'we1', position: i, weightMode: 'percentage', targetReps: 3, percentage: 90),
        ],
      ),
    ],
  );
}

final _retired = Exercise(id: 'e9', name: 'Muscle Snatch', isPredefined: true, retiredAt: DateTime(2026, 1, 1));

final _catalog = [
  const Exercise(id: 'e1', name: 'Clean Pull', isPredefined: true),
  const Exercise(id: 'e2', name: 'Snatch Pull', isPredefined: true),
  const Exercise(id: 'e3', name: 'Pull-Up', isPredefined: true, slug: 'pull_up', aliases: ['Chin-Up']),
  const Exercise(id: 'e4', name: 'Back Extension', isPredefined: true),
  const Exercise(id: 'e5', name: 'Dude Pulls', isPredefined: false, userId: 'u1'),
  const Exercise(id: 'e6', name: 'Front Squat', isPredefined: true),
  _retired,
];

const _ready = OnDeviceStatus(OnDeviceAvailability.ready, modelName: 'fake/model');
const _source = ExerciseSuggestSource(noun: 'workout', outline: 'Clean Pull: 4 × 3 · 90%\nFront Squat: 5 × 3 · 75%');

String _reply(List<(String, String)> picks) =>
    '{"suggestions":[${picks.map((p) => '{"name":"${p.$1}","reason":"${p.$2}"}').join(',')}]}';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('matching what the model says', () {
    test('keeps only real, active catalog rows not already in the workout, at most three', () {
      final matched = matchExerciseSuggestions(
        [
          {'name': 'Snatch Grip Shrug', 'reason': 'Invented'},
          {'name': 'muscle snatch', 'reason': 'Retired'},
          {'name': 'Clean Pull', 'reason': 'Already in it'},
          {'name': 'chin-up', 'reason': 'An alias'},
          {'name': 'Pull-Up', 'reason': 'The same row again'},
          {'name': 'Snatch Pull', 'reason': ' "Pairs with your clean pulls." '},
          {'name': 'Dude Pulls', 'reason': 'Custom'},
          {'name': 'Back Extension', 'reason': 'One too many'},
        ],
        _catalog,
        excludeIds: {'e1', 'e6'},
      );
      expect([for (final s in matched) s.exercise.id], ['e3', 'e2', 'e5']);
      expect(matched[1].reason, 'Pairs with your clean pulls');
    });

    test('anything but a list of objects is nothing', () {
      expect(matchExerciseSuggestions(null, _catalog), isEmpty);
      expect(matchExerciseSuggestions(['Snatch Pull'], _catalog), isEmpty);
    });

    test('the shortlist leaves out retired and added exercises, official ones first', () {
      expect(exerciseShortlist(_catalog, excludeIds: {'e1', 'e6'}), [
        'Back Extension',
        'Pull-Up',
        'Snatch Pull',
        'Dude Pulls',
      ]);
    });
  });

  group('the exercise picker', () {
    Future<void> openPicker(
      WidgetTester tester, {
      OnDeviceStatus onDevice = _ready,
      ExerciseSuggestSource? source = _source,
      required Future<ModelResponse> Function(ModelRequest request, int call) respond,
      List<String>? picked,
    }) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...aiDeviceOverrides(),
            exercisesProvider.overrideWith(_Catalog.new),
            recentExerciseIdsProvider.overrideWith((ref) async => const <String>[]),
            onDeviceAvailabilityProvider.overrideWithValue(onDevice),
            genkitProvider.overrideWith((ref) async => fakeGenkit(respond)),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => showExercisePickerSheet(
                    context,
                    addedExerciseIds: {'e1', 'e6'},
                    suggestFrom: source,
                    onPick: (e) async => picked?.add(e.id),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
    }

    testWidgets('suggests catalog exercises that fit, and a tap adds one', (tester) async {
      final requests = <ModelRequest>[];
      final picked = <String>[];
      await openPicker(
        tester,
        picked: picked,
        respond: (req, _) async {
          requests.add(req);
          return textResponse(_reply([('Snatch Grip Shrug', 'Made up'), ('Snatch Pull', 'Pairs with your clean pulls')]));
        },
      );

      expect(find.text('SUGGESTED FOR THIS WORKOUT'), findsOneWidget);
      expect(find.text('On this device'), findsOneWidget);
      expect(find.byKey(const ValueKey('exercise_picker_suggestion_e2')), findsOneWidget);
      expect(find.text('Pairs with your clean pulls'), findsOneWidget);
      expect(find.text('Snatch Grip Shrug'), findsNothing);

      final prompt = requests.single.messages.expand((m) => m.content).map((p) => p.text ?? '').join('\n');
      expect(prompt, contains('Front Squat: 5 × 3 · 75%'));
      expect(prompt, contains('Back Extension'));
      expect(prompt, isNot(contains('Muscle Snatch')));
      // The lifter's own words (the outline, custom names) stay out of the
      // system instructions.
      final system = requests.single.messages.where((m) => m.role == Role.system).expand((m) => m.content);
      expect(system.map((p) => p.text).join(), isNot(contains('Front Squat')));

      await tester.tap(find.byKey(const ValueKey('exercise_picker_suggestion_e2')));
      await tester.pumpAndSettle();
      expect(picked, ['e2']);
    });

    testWidgets('asks once per picker, not on every cleared search', (tester) async {
      var calls = 0;
      await openPicker(tester, respond: (req, _) async {
        calls++;
        return textResponse(_reply([('Pull-Up', 'An upper-body pull')]));
      });
      await tester.enterText(find.byKey(const Key('exercise_picker_search')), 'pull');
      await tester.pumpAndSettle();
      expect(find.text('SUGGESTED FOR THIS WORKOUT'), findsNothing);
      await tester.enterText(find.byKey(const Key('exercise_picker_search')), '');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('exercise_picker_suggestion_e3')), findsOneWidget);
      expect(calls, 1);
    });

    testWidgets('a failure says so and Retry asks again', (tester) async {
      var calls = 0;
      await openPicker(tester, respond: (req, _) async {
        calls++;
        if (calls == 1) throw Exception('model fell over');
        return textResponse(_reply([('Back Extension', 'A lighter hinge')]));
      });
      expect(find.byKey(const Key('exercise_picker_suggestions_retry')), findsOneWidget);

      await tester.tap(find.byKey(const Key('exercise_picker_suggestions_retry')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('exercise_picker_suggestion_e4')), findsOneWidget);
    });

    testWidgets('nothing usable from the model shows no section', (tester) async {
      await openPicker(tester, respond: (req, _) async => textResponse(_reply([('Snatch Grip Shrug', 'Made up')])));
      expect(find.text('SUGGESTED FOR THIS WORKOUT'), findsNothing);
      expect(find.text('ALL EXERCISES'), findsOneWidget);
    });

    testWidgets('hidden without an on-device model, and never asks', (tester) async {
      var calls = 0;
      await openPicker(
        tester,
        onDevice: const OnDeviceStatus(OnDeviceAvailability.downloadable),
        respond: (req, _) async {
          calls++;
          return textResponse('{}');
        },
      );
      expect(find.text('SUGGESTED FOR THIS WORKOUT'), findsNothing);
      expect(find.byKey(const Key('exercise_picker_suggestions_loading')), findsNothing);
      expect(calls, 0);
    });

    testWidgets('hidden when Suggestions is off in AI assistant, and never asks', (tester) async {
      SharedPreferences.setMockInitialValues({'ai_on_device_suggestions': false});
      var calls = 0;
      await openPicker(tester, respond: (req, _) async {
        calls++;
        return textResponse('{}');
      });
      expect(find.text('SUGGESTED FOR THIS WORKOUT'), findsNothing);
      expect(calls, 0);
    });

    testWidgets('hidden with nothing to suggest from', (tester) async {
      var calls = 0;
      await openPicker(
        tester,
        source: const ExerciseSuggestSource(noun: 'workout', outline: ''),
        respond: (req, _) async {
          calls++;
          return textResponse('{}');
        },
      );
      expect(find.text('SUGGESTED FOR THIS WORKOUT'), findsNothing);
      expect(calls, 0);
    });
  });

  testWidgets('the workout editor suggests from the exercises already in it', (tester) async {
    final requests = <ModelRequest>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...aiDeviceOverrides(),
          workoutDetailProvider('w1').overrideWith(_Detail.new),
          exercisesProvider.overrideWith(_Catalog.new),
          recentExerciseIdsProvider.overrideWith((ref) async => const <String>[]),
          unitPreferenceProvider.overrideWithValue('kg'),
          onDeviceAvailabilityProvider.overrideWithValue(_ready),
          genkitProvider.overrideWith(
            (ref) async => fakeGenkit((req, _) async {
              requests.add(req);
              return textResponse(_reply([('Clean Pull', 'Already there'), ('Snatch Pull', 'Pairs with your clean pulls')]));
            }),
          ),
        ],
        child: const MaterialApp(home: EditWorkoutScreen(workoutId: 'w1')),
      ),
    );
    await tester.pumpAndSettle();
    // Below the exercise card, in a lazy list: scroll until it's built.
    await tester.scrollUntilVisible(find.byKey(const Key('edit_workout_add_exercise')), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.byKey(const Key('edit_workout_add_exercise')));
    await tester.pumpAndSettle();

    final prompt = requests.single.messages.expand((m) => m.content).map((p) => p.text ?? '').join('\n');
    expect(prompt, contains('Clean Pull: 4 × 3 · 90%'));
    expect(find.byKey(const ValueKey('exercise_picker_suggestion_e2')), findsOneWidget);
    expect(find.byKey(const ValueKey('exercise_picker_suggestion_e1')), findsNothing);
  });
}
