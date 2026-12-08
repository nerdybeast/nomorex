import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nomorex/features/personal_bests/models/personal_best.dart';
import 'package:nomorex/features/personal_bests/providers/personal_bests_provider.dart';
import 'package:nomorex/features/personal_bests/screens/pr_history_screen.dart';
import 'package:nomorex/features/profile/providers/profile_provider.dart';
import 'package:nomorex/shared/widgets/pr_card.dart';

class _StubPersonalBestsNotifier extends PersonalBestsNotifier {
  _StubPersonalBestsNotifier(this._prs);
  final List<PersonalBest> _prs;

  @override
  Future<List<PersonalBest>> build() async => _prs;
}

class _RecordingPersonalBestsNotifier extends PersonalBestsNotifier {
  _RecordingPersonalBestsNotifier(this._prs, {this.onDelete});
  final List<PersonalBest> _prs;
  final void Function(String id)? onDelete;

  @override
  Future<List<PersonalBest>> build() async => _prs;

  @override
  Future<void> deletePr(String id) async {
    onDelete?.call(id);
  }
}

void main() {
  testWidgets('renders every history entry for the given exercise', (tester) async {
    final prs = [
      PersonalBest(
        id: '1',
        userId: 'u1',
        exerciseId: 'e1',
        exerciseName: 'Back Squat',
        weightKg: 100,
        reps: 5,
        date: DateTime(2026, 1, 1),
        notes: 'Felt strong, belt only, no wraps.\n'
            'Back tightened up on the walkout so next time set up shallower.',
        updatedAt: DateTime(2026, 1, 1),
      ),
      PersonalBest(
        id: '2',
        userId: 'u1',
        exerciseId: 'e1',
        exerciseName: 'Back Squat',
        weightKg: 90,
        reps: 5,
        date: DateTime(2025, 12, 1),
        updatedAt: DateTime(2025, 12, 1),
      ),
      // Different exercise — should not show up in history for e1.
      PersonalBest(
        id: '3',
        userId: 'u1',
        exerciseId: 'e2',
        exerciseName: 'Bench Press',
        weightKg: 80,
        reps: 5,
        date: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
      ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          personalBestsProvider.overrideWith(() => _StubPersonalBestsNotifier(prs)),
        ],
        child: const MaterialApp(home: PrHistoryScreen(exerciseId: 'e1')),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Max history'), findsOneWidget);
    expect(find.text('Back Squat'), findsWidgets);
    expect(find.text('Bench Press'), findsNothing);
  });

  testWidgets('shows the full note on a history entry', (tester) async {
    const note = 'Felt strong, belt only, no wraps.\n'
        'Back tightened up on the walkout so next time set up shallower.';
    final prs = [
      PersonalBest(
        id: '1',
        userId: 'u1',
        exerciseId: 'e1',
        exerciseName: 'Back Squat',
        weightKg: 100,
        reps: 5,
        date: DateTime(2026, 1, 1),
        notes: note,
        updatedAt: DateTime(2026, 1, 1),
      ),
      // No note — must not render an empty line.
      PersonalBest(
        id: '2',
        userId: 'u1',
        exerciseId: 'e1',
        exerciseName: 'Back Squat',
        weightKg: 90,
        reps: 5,
        date: DateTime(2025, 12, 1),
        updatedAt: DateTime(2025, 12, 1),
      ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          personalBestsProvider.overrideWith(() => _StubPersonalBestsNotifier(prs)),
        ],
        child: const MaterialApp(home: PrHistoryScreen(exerciseId: 'e1')),
      ),
    );
    await tester.pumpAndSettle();

    final noteFinder = find.text(note);
    expect(noteFinder, findsOneWidget);
    // Unclipped on the detail screen.
    expect(tester.widget<Text>(noteFinder).maxLines, isNull);
  });

  testWidgets('shows an empty state when the exercise has no history', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          personalBestsProvider.overrideWith(() => _StubPersonalBestsNotifier(const [])),
        ],
        child: const MaterialApp(home: PrHistoryScreen(exerciseId: 'e1')),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No maxes for this lift yet.'), findsOneWidget);
  });

  testWidgets('tapping the add button opens the add-PR form pre-filled from the most recent PR',
      (tester) async {
    final prs = [
      PersonalBest(
        id: '1',
        userId: 'u1',
        exerciseId: 'e1',
        exerciseName: 'Clean Pull',
        weightKg: 152,
        reps: 5,
        date: DateTime(2026, 8, 31),
        updatedAt: DateTime(2026, 8, 31),
      ),
      // Older — must not be the one the add button pre-fills from.
      PersonalBest(
        id: '2',
        userId: 'u1',
        exerciseId: 'e1',
        exerciseName: 'Clean Pull',
        weightKg: 140,
        reps: 3,
        date: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
      ),
    ];

    final router = GoRouter(
      initialLocation: '/prs/e1/history',
      routes: [
        GoRoute(
          path: '/prs/e1/history',
          builder: (_, _) => const PrHistoryScreen(exerciseId: 'e1'),
        ),
        GoRoute(
          path: '/prs/add',
          builder: (_, state) => Text('add:${state.uri.query}'),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          personalBestsProvider.overrideWith(() => _StubPersonalBestsNotifier(prs)),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    // The screen's main action, in the page and named, with the numbers it
    // starts from; not an unlabelled icon in the app bar.
    expect(find.descendant(of: find.byType(AppBar), matching: find.byKey(const Key('pr_history_add'))), findsNothing);
    expect(find.text('Add PR'), findsOneWidget);
    expect(find.textContaining('Starts from your latest PR: '), findsOneWidget);
    expect(find.textContaining('152 kg × 5 reps'), findsOneWidget);

    await tester.tap(find.byKey(const Key('pr_history_add')));
    await tester.pumpAndSettle();

    expect(find.text('add:exerciseId=e1&weightKg=152.0&reps=5'), findsOneWidget);
  });

  testWidgets('tapping the add button with no history opens a blank add-PR form',
      (tester) async {
    final router = GoRouter(
      initialLocation: '/prs/e1/history',
      routes: [
        GoRoute(
          path: '/prs/e1/history',
          builder: (_, _) => const PrHistoryScreen(exerciseId: 'e1'),
        ),
        GoRoute(
          path: '/prs/add',
          builder: (_, state) => Text('add:${state.uri.query}'),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          personalBestsProvider.overrideWith(() => _StubPersonalBestsNotifier(const [])),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('pr_history_add')));
    await tester.pumpAndSettle();

    expect(find.text('add:exerciseId=e1'), findsOneWidget);
  });

  testWidgets('tapping a row\'s delete icon opens a confirmation dialog', (tester) async {
    final prs = [
      PersonalBest(
        id: '1',
        userId: 'u1',
        exerciseId: 'e1',
        exerciseName: 'Back Squat',
        weightKg: 100,
        reps: 5,
        date: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
      ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          personalBestsProvider.overrideWith(() => _StubPersonalBestsNotifier(prs)),
        ],
        child: const MaterialApp(home: PrHistoryScreen(exerciseId: 'e1')),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();

    expect(find.text('Delete this entry?'), findsOneWidget);
  });

  testWidgets('canceling delete leaves deletePr uncalled', (tester) async {
    String? deletedId;
    final prs = [
      PersonalBest(
        id: '1',
        userId: 'u1',
        exerciseId: 'e1',
        exerciseName: 'Back Squat',
        weightKg: 100,
        reps: 5,
        date: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
      ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          personalBestsProvider.overrideWith(
            () => _RecordingPersonalBestsNotifier(prs, onDelete: (id) => deletedId = id),
          ),
        ],
        child: const MaterialApp(home: PrHistoryScreen(exerciseId: 'e1')),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();

    await tester.tap(find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text('Cancel'),
    ));
    await tester.pumpAndSettle();

    expect(deletedId, isNull);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('confirming delete calls deletePr with that entry\'s id', (tester) async {
    String? deletedId;
    final prs = [
      PersonalBest(
        id: '1',
        userId: 'u1',
        exerciseId: 'e1',
        exerciseName: 'Back Squat',
        weightKg: 100,
        reps: 5,
        date: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
      ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          personalBestsProvider.overrideWith(
            () => _RecordingPersonalBestsNotifier(prs, onDelete: (id) => deletedId = id),
          ),
        ],
        child: const MaterialApp(home: PrHistoryScreen(exerciseId: 'e1')),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();

    await tester.tap(find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text('Delete'),
    ));
    await tester.pumpAndSettle();

    expect(deletedId, '1');
  });

  group('all-time best', () {
    PersonalBest pr(String id, double weightKg, int reps, DateTime date) =>
        PersonalBest(
          id: id,
          userId: 'u1',
          exerciseId: 'e1',
          exerciseName: 'Back Squat',
          weightKg: weightKg,
          reps: reps,
          date: date,
          updatedAt: date,
        );

    Future<void> pumpHistory(WidgetTester tester, List<PersonalBest> prs) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            personalBestsProvider.overrideWith(() => _StubPersonalBestsNotifier(prs)),
            unitPreferenceProvider.overrideWithValue('kg'),
          ],
          child: const MaterialApp(home: PrHistoryScreen(exerciseId: 'e1')),
        ),
      );
      await tester.pumpAndSettle();
    }

    Finder badgeIn(String weight) => find.descendant(
          of: find.ancestor(
            of: find.descendant(
              of: find.byType(ListView),
              matching: find.text(weight),
            ).last,
            matching: find.byType(PrCard),
          ),
          matching: find.byKey(const Key('pr_card_all_time_best')),
        );

    testWidgets('summarizes and badges an older best separately from the latest entry',
        (tester) async {
      await pumpHistory(tester, [
        pr('latest', 100, 1, DateTime(2026, 3, 1)),
        pr('best', 120, 1, DateTime(2026, 1, 1)),
      ]);

      final current = find.byKey(const Key('pr_history_current_best'));
      final allTime = find.byKey(const Key('pr_history_all_time_best'));
      expect(find.descendant(of: current, matching: find.text('100 kg')), findsOneWidget);
      expect(find.descendant(of: allTime, matching: find.text('120 kg')), findsOneWidget);

      expect(find.byKey(const Key('pr_card_all_time_best')), findsOneWidget);
      expect(badgeIn('120 kg'), findsOneWidget);
      expect(badgeIn('100 kg'), findsNothing);
    });

    testWidgets('badges the latest entry when it is the best, with no separate Best column',
        (tester) async {
      await pumpHistory(tester, [
        pr('latest', 130, 1, DateTime(2026, 3, 1)),
        pr('older', 120, 1, DateTime(2026, 1, 1)),
      ]);

      // The current max is the best, so the summary shows it once.
      expect(find.byKey(const Key('pr_history_all_time_best')), findsNothing);
      expect(badgeIn('130 kg'), findsOneWidget);
      expect(badgeIn('120 kg'), findsNothing);
    });

    testWidgets('omits the all-time column when no entry can be estimated',
        (tester) async {
      await pumpHistory(tester, [pr('high', 60, 15, DateTime(2026, 1, 1))]);

      expect(find.byKey(const Key('pr_history_current_best')), findsOneWidget);
      expect(find.byKey(const Key('pr_history_all_time_best')), findsNothing);
      expect(find.byKey(const Key('pr_card_all_time_best')), findsNothing);
    });
  });

  testWidgets('only records carry the trophy; other entries say what they are', (tester) async {
    PersonalBest entry(String id, double kg, DateTime date, MaxKind kind) => PersonalBest(
          id: id,
          userId: 'u1',
          exerciseId: 'e1',
          exerciseName: 'Back Squat',
          weightKg: kg,
          reps: 1,
          date: date,
          updatedAt: date,
          kind: kind,
        );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          personalBestsProvider.overrideWith(() => _StubPersonalBestsNotifier([
                entry('c', 120, DateTime(2026, 3, 1), MaxKind.current),
                entry('w', 117, DateTime(2026, 2, 1), MaxKind.fromWorkout),
                entry('r', 140, DateTime(2024, 3, 12), MaxKind.record),
              ])),
          unitPreferenceProvider.overrideWithValue('kg'),
        ],
        child: const MaterialApp(home: PrHistoryScreen(exerciseId: 'e1')),
      ),
    );
    await tester.pumpAndSettle();

    final list = find.byType(ListView);
    await tester.scrollUntilVisible(find.text('Record'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.descendant(of: list, matching: find.byKey(const Key('pr_card_trophy'))), findsOneWidget);
    expect(find.text('Current max'), findsWidgets);
    expect(find.text('From a workout'), findsOneWidget);
  });

  testWidgets('Update current max opens the sheet from the current max', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          personalBestsProvider.overrideWith(() => _StubPersonalBestsNotifier([
                PersonalBest(
                  id: '1',
                  userId: 'u1',
                  exerciseId: 'e1',
                  exerciseName: 'Back Squat',
                  weightKg: 140,
                  reps: 1,
                  date: DateTime(2024, 3, 12),
                  updatedAt: DateTime(2024, 3, 12),
                ),
              ])),
          unitPreferenceProvider.overrideWithValue('kg'),
        ],
        child: const MaterialApp(home: PrHistoryScreen(exerciseId: 'e1')),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('pr_history_update_max')));
    await tester.pumpAndSettle();
    expect(find.text('Save current max'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('update_max_weight')), matching: find.text('140')), findsOneWidget);
  });
}
