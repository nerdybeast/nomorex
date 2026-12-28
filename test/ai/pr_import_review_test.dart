import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nomorex/core/theme/app_theme.dart';
import 'package:nomorex/core/utils/one_rep_max_formula.dart';
import 'package:nomorex/features/ai/providers/ai_import_review_provider.dart';
import 'package:nomorex/features/ai/screens/ai_import_review_screen.dart';
import 'package:nomorex/features/exercises/models/exercise.dart';
import 'package:nomorex/features/exercises/providers/exercises_provider.dart';
import 'package:nomorex/features/personal_bests/models/personal_best.dart';
import 'package:nomorex/features/personal_bests/providers/personal_bests_provider.dart';
import 'package:nomorex/features/profile/providers/profile_provider.dart';

import '../personal_bests/fake_personal_bests.dart';
import 'ai_import_job_fakes.dart';

class _Exercises extends ExercisesNotifier {
  @override
  Future<List<Exercise>> build() async => const [
    Exercise(id: 'squat', name: 'Back Squat', isPredefined: true),
    Exercise(id: 'front', name: 'Front Squat', isPredefined: true),
  ];
}

class _Review extends AiImportReviewNotifier {
  _Review(this.payload, {this.status = 'ready'});

  final Map<String, dynamic> payload;
  final String status;
  final fail = ValueNotifier(false);
  final accepted = <Map<String, dynamic>>[];

  @override
  Future<AiImportReview?> fetchReview(String jobId) async => AiImportReview.fromJson({
    'id': jobId,
    'import_id': 'import-j1',
    'status': status,
    'requested_type': 'prs',
    'accepted_pr_count': status == 'accepted' ? 3 : null,
    'ai_import_results': status == 'ready' ? {'payload': payload} : null,
  });

  @override
  Future<AcceptedImport> acceptImport(String jobId, Map<String, dynamic> reviewed, String today) async {
    if (fail.value) throw StateError('offline');
    accepted.add(reviewed);
    return (workoutId: null, programId: null, prCount: (reviewed['prs'] as List).length);
  }
}

Map<String, dynamic> _pr(String name, num weight, [Map<String, dynamic> rest = const {}]) => {
  'name': name,
  'match': null,
  'weight': weight,
  'unit': 'lb',
  'reps': 1,
  ...rest,
};

Future<_Review> _pump(
  WidgetTester tester,
  List<Map<String, dynamic>> prs, {
  List<PersonalBest> saved = const [],
  List<Map<String, dynamic>> notImported = const [],
  String status = 'ready',
  Size size = const Size(390, 2400),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final review = _Review({'type': 'prs', 'prs': prs, 'notImported': notImported}, status: status);
  final router = GoRouter(
    initialLocation: '/review',
    routes: [
      GoRoute(path: '/review', builder: (_, _) => const AiImportReviewScreen(jobId: 'j1')),
      GoRoute(path: '/shell/training/prs', builder: (_, _) => const Scaffold(body: Text('Maxes view'))),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...jobOverrides(FakeJobServer()..jobs['u1'] = [testJob('j1', 'ready', type: 'prs')], FakeSubscriber()),
        aiImportReviewProvider('j1').overrideWith(() => review),
        exercisesProvider.overrideWith(_Exercises.new),
        personalBestsProvider.overrideWith(() => FakePersonalBests(saved)),
        unitPreferenceProvider.overrideWithValue('lbs'),
        oneRepMaxFormulaProvider.overrideWithValue(OneRepMaxFormula.brzycki),
      ],
      child: MaterialApp.router(theme: AppTheme.dark(), routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return review;
}

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

List<Map<String, dynamic>> _sent(_Review review) => (review.accepted.single['prs'] as List).cast();

bool _canSave(WidgetTester tester) => tester.widget<FilledButton>(find.byKey(const Key('pr_review_save'))).enabled;

void main() {
  testWidgets('saves the ticked PRs and opens Maxes', (tester) async {
    final review = await _pump(tester, [
      _pr('Back Squat', 315, {'date': '2025-06-13'}),
      _pr('Back Squat', 295, {'date': '2024-03-09'}),
      _pr('BTN Jerk', 225),
    ]);
    expect(find.text('Not in your exercises. Saved as a custom one.'), findsOneWidget);
    expect(find.textContaining('No date · using today'), findsOneWidget);

    await _tap(tester, 'pr_review_tick_1');
    expect(find.text('Save 2 PRs'), findsOneWidget);
    await _tap(tester, 'pr_review_save');
    expect(_sent(review).map((p) => p['name']), ['Back Squat', 'BTN Jerk']);
    expect(find.text('Maxes view'), findsOneWidget);
    expect(find.text('Saved 2 PRs across 2 lifts'), findsOneWidget);
  });

  testWidgets('Save waits for the unit and the date order', (tester) async {
    final review = await _pump(tester, [
      {
        ..._pr('Back Squat', 180, {
          'dateText': '3/4/24',
          'dateOptions': {'mdy': '2024-03-04', 'dmy': '2024-04-03'},
        }),
      }..remove('unit'),
    ]);
    expect(find.text('Answer the two questions above to save.'), findsOneWidget);
    expect(find.textContaining('180 (kg or lbs?)'), findsOneWidget);
    expect(_canSave(tester), isFalse);

    await tester.tap(find.text('kg'));
    await tester.pumpAndSettle();
    expect(find.text('Answer the question above to save.'), findsOneWidget);
    await tester.tap(find.text('Apr 3, 2024'));
    await tester.pumpAndSettle();
    expect(_canSave(tester), isTrue);
    await _tap(tester, 'pr_review_save');
    expect(_sent(review).single, containsPair('date', '2024-04-03'));
    expect(_sent(review).single, containsPair('weightKg', 180.0));
  });

  testWidgets('one date for every lift without one, with Undo', (tester) async {
    await _pump(tester, [_pr('Back Squat', 315), _pr('Front Squat', 265)]);
    expect(find.text('2 lifts have no date'), findsOneWidget);
    await _tap(tester, 'pr_review_date_all');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.textContaining('2 lifts dated'), findsOneWidget);
    expect(find.textContaining('No date'), findsNothing);
    await _tap(tester, 'pr_review_dated_undo');
    expect(find.text('2 lifts have no date'), findsOneWidget);
  });

  testWidgets('a current max stays unless the lifter takes the imported one', (tester) async {
    final review = await _pump(
      tester,
      [_pr('Back Squat', 405, {'date': '2025-03-02'})],
      saved: [squatEntry('a', 174.633, DateTime(2026, 6, 1), kind: MaxKind.current)],
    );
    expect(find.text('Keep 385 lbs'), findsOneWidget);
    await _tap(tester, 'pr_review_max_use_squat');
    expect(find.text('Percentage sets will be worked out from 405 lbs.'), findsOneWidget);
    await _tap(tester, 'pr_review_save');
    expect(_sent(review).single['useAsCurrentMax'], isTrue);
  });

  testWidgets('a PR already saved starts unticked, so there may be nothing to save', (tester) async {
    await _pump(
      tester,
      [_pr('Back Squat', 315, {'date': '2025-06-13'})],
      saved: [squatEntry('a', 142.882, DateTime(2025, 6, 13))],
    );
    expect(find.textContaining('already saved'), findsOneWidget);
    expect(find.text('Tick at least one PR to save.'), findsOneWidget);
    expect(_canSave(tester), isFalse);
  });

  testWidgets('tapping a PR fixes its unit and reps', (tester) async {
    final review = await _pump(tester, [
      _pr('Back Squat', 100, {'date': '2025-06-13', 'text': 'BS 100 x 1'}),
    ]);
    await _tap(tester, 'pr_review_edit_0');
    expect(find.text('Your file says “BS 100 x 1”'), findsOneWidget);
    await tester.tap(find.text('kg'));
    await tester.tap(find.descendant(of: find.byKey(const Key('pr_edit_reps')), matching: find.byIcon(Icons.add)));
    await tester.pumpAndSettle();
    await _tap(tester, 'pr_edit_done');
    await _tap(tester, 'pr_review_save');
    expect(_sent(review).single, allOf(containsPair('weightKg', 100.0), containsPair('reps', 2)));
  });

  testWidgets('a failed save keeps the review', (tester) async {
    final review = await _pump(tester, [_pr('Back Squat', 315, {'date': '2025-06-13'})]);
    review.fail.value = true;
    await _tap(tester, 'pr_review_save');
    expect(find.byKey(const Key('pr_review_error')), findsOneWidget);
    review.fail.value = false;
    await _tap(tester, 'pr_review_save');
    expect(find.text('Maxes view'), findsOneWidget);
  });

  testWidgets('one already saved leads to Maxes', (tester) async {
    await _pump(tester, const [], status: 'accepted');
    await tester.tap(find.text('Open Maxes'));
    await tester.pumpAndSettle();
    expect(find.text('Maxes view'), findsOneWidget);
  });
}
