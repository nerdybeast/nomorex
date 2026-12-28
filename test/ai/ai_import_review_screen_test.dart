import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nomorex/features/ai/models/ai_import_result.dart';
import 'package:nomorex/features/ai/providers/ai_import_review_provider.dart';
import 'package:nomorex/features/ai/screens/ai_import_review_screen.dart';
import 'package:nomorex/features/ai/utils/genkit_call.dart';
import 'package:nomorex/features/exercises/models/exercise.dart';
import 'package:nomorex/features/exercises/providers/exercises_provider.dart';

import 'ai_import_job_fakes.dart';
import 'ai_import_review_fixtures.dart';
import 'package:nomorex/features/ai/utils/import_file_cache.dart';
import 'package:nomorex/features/ai/providers/ai_import_runs_provider.dart';

/// What the fake server was asked to do.
class ReviewServer {
  ReviewServer(this.review);

  AiImportReview? review;
  final List<Map<String, dynamic>> accepted = [];
  final List<(String, String)> reruns = [];
  Object? acceptError;
  Object? rerunError;
}

class FakeReviewNotifier extends AiImportReviewNotifier {
  FakeReviewNotifier(this.server);
  final ReviewServer server;

  @override
  Future<AiImportReview?> fetchReview(String jobId) async => server.review;

  @override
  Future<AcceptedImport> acceptImport(String jobId, Map<String, dynamic> reviewed, String today) async {
    if (server.acceptError case final e?) throw e;
    server.accepted.add(reviewed);
    return server.review!.type == 'program'
        ? (workoutId: null, programId: 'p-new', prCount: null)
        : (workoutId: 'w-new', programId: null, prCount: null);
  }

  @override
  Future<String> startImport(String importId, String type) async {
    if (server.rerunError case final e?) throw e;
    server.reruns.add((importId, type));
    return 'j2';
  }
}

class FakeExercises extends ExercisesNotifier {
  @override
  Future<List<Exercise>> build() async => const [
    Exercise(id: 'ex-bp', name: 'Bench Press', isPredefined: true),
    Exercise(id: 'ex-bs', name: 'Back Squat', isPredefined: true),
    Exercise(id: 'ex-ps', name: 'Paused Back Squat', isPredefined: false, userId: 'u1'),
  ];
}

AiImportReview readyReview(Map<String, dynamic> payload, {String status = 'ready', String provider = 'hosted'}) =>
    AiImportReview(
      jobId: 'j1',
      importId: 'import-j1',
      status: status,
      provider: provider,
      type: payload['type'] as String,
      result: status == 'ready' ? AiImportResult.fromJson(payload) : null,
      acceptedWorkoutId: status == 'accepted' ? 'w-old' : null,
    );

/// Re-runs from this device's copy without reading anything.
class _RerunIntake extends AiImportRunsNotifier {
  final reruns = <(String, String?)>[];

  @override
  Map<String, ImportRun> build() => const {};

  @override
  Future<bool> rerunFromCache(String importId, String? requestedType) async {
    reruns.add((importId, requestedType));
    return true;
  }
}

void main() {
  late ReviewServer server;
  late FakeJobServer jobs;

  late _RerunIntake intake;

  Future<void> pump(
    WidgetTester tester,
    AiImportReview? review, {
    Size size = const Size(900, 3200),
    CachedImport? cached,
  }) async {
    intake = _RerunIntake();
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    server = ReviewServer(review);
    jobs = FakeJobServer()..jobs['u1'] = [testJob('j1', 'ready')];

    final router = GoRouter(
      initialLocation: '/shell/home',
      routes: [
        GoRoute(
          path: '/shell/home',
          builder: (_, _) => const Scaffold(body: Text('Home screen')),
        ),
        GoRoute(
          path: '/ai-import/review/:jobId',
          builder: (_, s) => AiImportReviewScreen(jobId: s.pathParameters['jobId']!),
        ),
        GoRoute(path: '/ai-import', builder: (_, _) => const Scaffold(body: Text('Import screen'))),
        GoRoute(
          path: '/workouts/:id',
          builder: (_, s) => Scaffold(body: Text('Workout ${s.pathParameters['id']}')),
        ),
        GoRoute(
          path: '/programs/:id',
          builder: (_, s) => Scaffold(body: Text('Program ${s.pathParameters['id']}')),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...jobOverrides(jobs, FakeSubscriber()),
          aiImportReviewProvider('j1').overrideWith(() => FakeReviewNotifier(server)),
          exercisesProvider.overrideWith(FakeExercises.new),
          cachedImportProvider('import-j1').overrideWith((ref) async => cached),
          aiImportRunsProvider.overrideWith(() => intake),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    router.push('/ai-import/review/j1');
    await tester.pumpAndSettle();
  }

  FilledButton acceptButton(WidgetTester tester) =>
      tester.widget<FilledButton>(find.byKey(const Key('ai_import_review_accept')));

  Future<void> tapKey(WidgetTester tester, String key) async {
    final finder = find.byKey(Key(key));
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  group('sets measured by time, distance or calories (#218)', () {
    testWidgets('read as what each set asks for', (tester) async {
      await pump(tester, readyReview(conditioningResult()));
      expect(find.textContaining('5 × 15 cal · no load'), findsOneWidget);
      expect(find.textContaining('4 × 500 m · no load · for time'), findsOneWidget);
      expect(find.textContaining('3 × 40 m @ 32 kg'), findsOneWidget);
      expect(find.textContaining('3 × 20 · choose load'), findsOneWidget);
    });

    testWidgets('a set read as reps can be fixed to calories with no load, and saves that way', (tester) async {
      await pump(tester, readyReview(conditioningResult()));
      await tapKey(tester, 'import_fix_set_0.0.0.3.0');
      await tester.tap(find.byKey(const Key('import_fix_measure_calories')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('import_fix_amount')), '20');
      await tester.tap(find.byKey(const Key('import_fix_no_load')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('import_fix_save')));
      await tester.pumpAndSettle();

      expect(find.textContaining('3 × 20 cal · no load'), findsOneWidget);
      expect(find.text('Changed by you'), findsOneWidget);

      await tapKey(tester, 'ai_import_review_accept');
      final exercises = server.accepted.single['weeks'][0]['days'][0]['sessions'][0]['exercises'] as List;
      expect(exercises[3]['sets'][0], {'sets': 3, 'measure': 'calories', 'amount': 20.0, 'noLoad': true});
      expect(exercises[2]['sets'][0], {'sets': 3, 'measure': 'distance', 'amount': 40, 'weightKg': 32.0},
          reason: 'a carry keeps its load, in kg');
    });

    testWidgets('a distance is typed in the chosen unit and saved in meters', (tester) async {
      await pump(tester, readyReview(conditioningResult()));
      await tapKey(tester, 'import_fix_set_0.0.0.1.0');
      expect(tester.widget<TextField>(find.byKey(const Key('import_fix_amount'))).controller!.text, '500');
      await tester.tap(find.byKey(const Key('import_fix_distance_unit')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('km').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('import_fix_amount')), '2');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('import_fix_save')));
      await tester.pumpAndSettle();
      expect(find.textContaining('4 × 2 km · no load · for time'), findsOneWidget);

      await tapKey(tester, 'ai_import_review_accept');
      final row = (server.accepted.single['weeks'][0]['days'][0]['sessions'][0]['exercises'] as List)[1];
      expect(row['sets'][0],
          {'sets': 4, 'measure': 'distance', 'amount': 2000.0, 'distanceUnit': 'metric', 'score': 'time', 'noLoad': true});
    });

    testWidgets('a distance printed in miles reads "1 mi" for a metric lifter, and stays in miles', (tester) async {
      final result = conditioningResult();
      final row = result['weeks'][0]['days'][0]['sessions'][0]['exercises'][1] as Map<String, dynamic>;
      row['sets'] = [
        {'sets': 1, 'measure': 'distance', 'amount': 1609.344, 'distanceUnit': 'imperial', 'noLoad': true},
      ];
      await pump(tester, readyReview(result));
      expect(find.textContaining('1 × 1 mi · no load'), findsOneWidget);
      expect(find.textContaining('km'), findsNothing);

      // Fixing it opens in miles; saving keeps the mile and its unit.
      await tapKey(tester, 'import_fix_set_0.0.0.1.0');
      expect(tester.widget<TextField>(find.byKey(const Key('import_fix_amount'))).controller!.text, '1');
      await tester.enterText(find.byKey(const Key('import_fix_amount')), '2');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('import_fix_save')));
      await tester.pumpAndSettle();
      expect(find.textContaining('1 × 2 mi · no load'), findsOneWidget);

      await tapKey(tester, 'ai_import_review_accept');
      final saved = (server.accepted.single['weeks'][0]['days'][0]['sessions'][0]['exercises'] as List)[1];
      expect(saved['sets'][0]['distanceUnit'], 'imperial');
      expect(saved['sets'][0]['amount'] as double, closeTo(3218.688, 1e-6));
    });

    testWidgets('an amount the database refuses keeps Save off', (tester) async {
      await pump(tester, readyReview(conditioningResult()));
      await tapKey(tester, 'import_fix_set_0.0.0.0.0');
      await tester.enterText(find.byKey(const Key('import_fix_amount')), '0');
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(find.byKey(const Key('import_fix_save'))).onPressed, isNull);
      expect(find.text('Not a value a set can have'), findsOneWidget);
    });
  });

  group('a workout', () {
    testWidgets('previews everything that was read', (tester) async {
      await pump(tester, readyReview(workoutResult()));

      expect(find.text('A workout'), findsOneWidget);
      expect(find.text('4 exercises'), findsOneWidget);
      expect(find.text('Extract as a program instead'), findsOneWidget);
      expect(find.text('Lower body A'), findsOneWidget, reason: 'the title field');
      expect(find.text('Front Squat'), findsOneWidget);
      expect(find.textContaining('3 × 3 @ 70–72.5% of 2 Hang Clean + 1 Jerk'), findsOneWidget);
      expect(find.textContaining('4 × 6 @ 225 lbs · RPE 7–8'), findsOneWidget);
      expect(find.textContaining('100 (unit?)'), findsOneWidget);
      expect(find.textContaining('2 × 10 · choose load'), findsOneWidget);
      expect(find.text('light by feel'), findsOneWidget);
      expect(find.text('Best guess: Bench Press. Check it.'), findsWidgets);
    });

    testWidgets('shows flagged notes and leaves unread values visibly empty', (tester) async {
      await pump(tester, readyReview(workoutResult()));

      expect(find.text("COULDN'T BE STRUCTURED"), findsOneWidget);
      expect(find.text('Walking lunge 3 x 12 light by feel'), findsOneWidget);
      expect(find.text('WORKOUT, DAY 1, LOWER BODY A, WALKING LUNGE'), findsOneWidget);
      expect(find.textContaining('5 × — @ 75%'), findsOneWidget);
      expect(find.text("Couldn't read: reps"), findsOneWidget);
      expect(find.text('Reps as printed: 2+l'), findsOneWidget);
    });

    testWidgets('warns about a handwritten import beside Accept', (tester) async {
      await pump(tester, readyReview(workoutResult()));
      expect(find.byKey(const Key('ai_import_review_handwritten')), findsOneWidget);
    });

    testWidgets('Accept stays disabled until the unit is chosen, then saves in kg', (tester) async {
      await pump(tester, readyReview(workoutResult()));

      expect(acceptButton(tester).onPressed, isNull);
      expect(find.byKey(const Key('ai_import_review_unit_hint')), findsOneWidget);

      await tester.tap(find.descendant(of: find.byKey(const Key('ai_import_review_unit')), matching: find.text('lbs')));
      await tester.pumpAndSettle();
      expect(acceptButton(tester).onPressed, isNotNull);
      expect(find.textContaining('100 lbs'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('ai_import_review_title')), 'Leg day');
      await tapKey(tester, 'ai_import_review_accept');

      final saved = server.accepted.single;
      expect(saved['title'], 'Leg day');
      final exercises = saved['weeks'][0]['days'][0]['exercises'] as List;
      expect(exercises[1]['sets'][0]['weightKg'], 45.359);
      expect(exercises[2]['sets'][0]['weightKg'], 102.058);
      expect(find.text('Workout w-new'), findsOneWidget, reason: 'opens the new workout');
      expect(jobs.filesRemoved, ['u1/import-j1'], reason: 'the uploads are deleted once saved');
    });

    testWidgets('an AI-written description is labelled, and saves as edited', (tester) async {
      await pump(
        tester,
        readyReview({...programResult(), 'description': 'A squat block.', 'descriptionGenerated': true}),
      );

      expect(find.text('A squat block.'), findsOneWidget, reason: 'the description field');
      expect(find.textContaining('Written by AI'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('ai_import_review_description')), 'Coach Sam\'s block.');
      await tapKey(tester, 'ai_import_review_accept');
      expect(server.accepted.single['description'], "Coach Sam's block.");
    });

    testWidgets("a description copied from the file isn't labelled, and clearing it saves none", (tester) async {
      await pump(tester, readyReview({...programResult(), 'description': 'From the sheet.'}));

      expect(find.textContaining('Written by AI'), findsNothing);
      await tester.enterText(find.byKey(const Key('ai_import_review_description')), '  ');
      await tapKey(tester, 'ai_import_review_accept');
      expect(server.accepted.single['description'], isNull);
    });

    testWidgets('a file deletion that fails doesn\'t fail the save', (tester) async {
      await pump(tester, readyReview(programResult()));
      jobs.removeError = Exception('storage down');
      await tapKey(tester, 'ai_import_review_accept');
      expect(server.accepted, hasLength(1));
      expect(find.text('Program p-new'), findsOneWidget, reason: 'the daily cleanup deletes them instead');
    });

    testWidgets('a failed save keeps the review and can be retried', (tester) async {
      await pump(tester, readyReview(workoutResult()));
      await tester.tap(find.descendant(of: find.byKey(const Key('ai_import_review_unit')), matching: find.text('kg')));
      await tester.enterText(find.byKey(const Key('ai_import_review_title')), 'Kept title');
      await tester.pumpAndSettle();

      server.acceptError = Exception('offline');
      await tapKey(tester, 'ai_import_review_accept');

      expect(find.byKey(const Key('ai_import_review_error')), findsOneWidget);
      expect(find.text('Kept title'), findsOneWidget);
      expect(find.text('Front Squat'), findsOneWidget);
      expect(acceptButton(tester).onPressed, isNotNull);

      server.acceptError = null;
      await tapKey(tester, 'ai_import_review_accept');
      expect(server.accepted.single['title'], 'Kept title');
      expect(find.text('Workout w-new'), findsOneWidget);
    });

    testWidgets('a custom exercise fix applies to every occurrence', (tester) async {
      await pump(tester, readyReview(workoutResult()));
      expect(find.text('2 Hang Clean + 1 Jerk (2 times)'), findsOneWidget);

      await tapKey(tester, 'ai_import_review_fix_0');
      await tester.enterText(find.byKey(const Key('ai_import_fix_custom_name')), 'Clean complex');
      await tapKey(tester, 'ai_import_fix_custom');

      expect(find.text('Saved as a new custom exercise, "Clean complex"'), findsNWidgets(2));
      expect(find.textContaining('of Clean complex'), findsOneWidget);

      await tester.tap(find.descendant(of: find.byKey(const Key('ai_import_review_unit')), matching: find.text('kg')));
      await tester.pumpAndSettle();
      await tapKey(tester, 'ai_import_review_accept');

      final exercises = server.accepted.single['weeks'][0]['days'][0]['exercises'] as List;
      expect(exercises[3]['name'], 'Clean complex');
      expect(exercises[0]['sets'][0]['basisExercise']['name'], 'Clean complex');
    });

    testWidgets('a guess can be replaced with one of the user\'s exercises', (tester) async {
      await pump(tester, readyReview(workoutResult()));

      await tapKey(tester, 'ai_import_review_fix_1');
      await tester.enterText(find.byType(TextFormField), 'bench');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bench Press').last);
      await tester.pumpAndSettle();

      expect(find.text('Saved as Bench Press'), findsNWidgets(2));
      await tester.tap(find.descendant(of: find.byKey(const Key('ai_import_review_unit')), matching: find.text('kg')));
      await tester.pumpAndSettle();
      await tapKey(tester, 'ai_import_review_accept');
      final bench = (server.accepted.single['weeks'][0]['days'][0]['exercises'] as List)[2];
      expect(bench['match'], {'exerciseId': 'ex-bp', 'name': 'Bench Press', 'confidence': 'exact'});
    });
  });

  group('a program', () {
    testWidgets('previews weeks, days and rest days, and saves without a unit choice', (tester) async {
      await pump(tester, readyReview(programResult()));

      expect(find.text('A program'), findsOneWidget);
      expect(find.text('2 weeks · 2 training days · 2 rest days'), findsOneWidget);
      expect(find.text('Extract as a workout instead'), findsOneWidget);
      expect(find.text('Week 1'), findsOneWidget);
      expect(find.text('Week 2'), findsOneWidget);
      expect(find.text('MONDAY'), findsNWidgets(2));
      expect(find.text('TUESDAY'), findsNWidgets(2));
      expect(find.text('Rest day'), findsNWidgets(2));
      expect(find.byKey(const Key('ai_import_review_unit')), findsNothing);
      expect(find.byKey(const Key('ai_import_review_handwritten')), findsNothing);

      await tapKey(tester, 'ai_import_review_fix_0');
      await tester.enterText(find.byType(TextFormField), 'paused');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Paused Back Squat'));
      await tester.pumpAndSettle();

      await tapKey(tester, 'ai_import_review_accept');
      final weeks = server.accepted.single['weeks'] as List;
      for (final week in weeks) {
        expect(week['days'][0]['exercises'][1]['match']['exerciseId'], 'ex-ps');
      }
      expect(find.text('Program p-new'), findsOneWidget, reason: 'opens the new program');
    });

    testWidgets('a long program can be scrolled to its last week', (tester) async {
      await pump(tester, readyReview(programResult(weeks: 16)), size: const Size(400, 800));
      expect(find.text('Week 16'), findsNothing, reason: 'built lazily');

      await tester.scrollUntilVisible(
        find.text('Week 16'),
        600,
        // The list's own Scrollable; the title field has one too.
        scrollable: find
            .descendant(of: find.byKey(const Key('ai_import_review_list')), matching: find.byType(Scrollable))
            .first,
      );
      expect(find.text('Week 16'), findsOneWidget);
      expect(find.byKey(const Key('ai_import_review_accept')), findsOneWidget, reason: 'Accept stays in reach');
    });
  });

  group('re-run and discard', () {
    testWidgets('re-runs as the other type after warning it uses an import', (tester) async {
      await pump(tester, readyReview(programResult()));

      await tapKey(tester, 'ai_import_review_rerun');
      expect(find.textContaining('uses one of your imports'), findsOneWidget);
      await tester.tap(find.text('Extract as a workout'));
      await tester.pumpAndSettle();

      expect(server.reruns, [('import-j1', 'workout')]);
      expect(find.text('Home screen'), findsOneWidget);
    });

    testWidgets('a refused re-run explains why and stays on the review', (tester) async {
      await pump(tester, readyReview(programResult()));
      server.rerunError = const GenkitFlowException('RESOURCE_EXHAUSTED', 'daily_limit');

      await tapKey(tester, 'ai_import_review_rerun');
      await tester.tap(find.text('Extract as a workout'));
      await tester.pumpAndSettle();

      expect(find.text("You've reached today's import limit."), findsOneWidget);
      expect(find.text('Week 1'), findsOneWidget);
    });

    testWidgets("a run with the lifter's key re-runs from this device's copy", (tester) async {
      await pump(
        tester,
        readyReview(programResult(), provider: 'gemini'),
        cached: CachedImport(importId: 'import-j1', provider: 'gemini', pages: const [], jobId: 'j1'),
      );
      expect(find.text('Uses your Gemini key again'), findsOneWidget);

      await tapKey(tester, 'ai_import_review_rerun');
      expect(find.textContaining('with Gemini, using your key'), findsOneWidget);
      await tester.tap(find.text('Extract as a workout'));
      await tester.pumpAndSettle();

      expect(intake.reruns, [('import-j1', 'workout')]);
      expect(server.reruns, isEmpty, reason: 'never the hosted path');
      expect(find.text('Import screen'), findsOneWidget);
    });

    testWidgets("a run with the lifter's key can't be re-run once this device lacks the files", (tester) async {
      await pump(tester, readyReview(programResult(), provider: 'gemini'));
      expect(find.byKey(const Key('ai_import_review_rerun')), findsNothing);
      expect(find.byKey(const Key('ai_import_review_accept')), findsOneWidget);
    });

    testWidgets('cancelling the re-run does nothing', (tester) async {
      await pump(tester, readyReview(workoutResult()));
      await tapKey(tester, 'ai_import_review_rerun');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(server.reruns, isEmpty);
    });

    testWidgets('discards after confirming', (tester) async {
      await pump(tester, readyReview(workoutResult()));

      await tapKey(tester, 'ai_import_review_discard');
      await tester.tap(find.widgetWithText(FilledButton, 'Discard').last);
      await tester.pumpAndSettle();

      expect(jobs.discarded, ['j1']);
      expect(jobs.filesRemoved, ['u1/import-j1']);
      expect(server.accepted, isEmpty);
      expect(find.text('Home screen'), findsOneWidget);
    });
  });

  group('not reviewable', () {
    testWidgets('an accepted import links to what it became', (tester) async {
      await pump(tester, readyReview(workoutResult(), status: 'accepted'));
      expect(find.text('This import has already been saved.'), findsOneWidget);
      await tester.tap(find.text('Open workout'));
      await tester.pumpAndSettle();
      expect(find.text('Workout w-old'), findsOneWidget);
    });

    testWidgets('a missing import says so', (tester) async {
      await pump(tester, null);
      expect(find.text('This import is no longer available.'), findsOneWidget);
    });
  });
}
