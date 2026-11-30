import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nomorex/features/shell/nav_section.dart';
import 'package:nomorex/features/training/screens/training_screen.dart';
import 'package:nomorex/features/personal_bests/models/personal_best.dart';
import 'package:nomorex/features/personal_bests/providers/personal_bests_provider.dart';
import 'package:nomorex/features/personal_bests/screens/prs_view.dart';
import 'package:nomorex/shared/widgets/dashboard_empty_state_card.dart';
import 'package:nomorex/shared/widgets/pr_card.dart';

import '../support/call_counter.dart';

final _prs = [
  PersonalBest(
    id: '1',
    userId: 'u1',
    exerciseId: 'e1',
    exerciseName: 'Back Squat',
    weightKg: 100,
    reps: 5,
    date: DateTime(2026, 1, 1),
    notes: 'Felt strong, belt only.',
    updatedAt: DateTime(2026, 1, 1),
  ),
];

class _RecordingPersonalBestsNotifier extends PersonalBestsNotifier {
  _RecordingPersonalBestsNotifier(this.onRefresh);
  final VoidCallback onRefresh;
  final refreshes = CallCounter();

  @override
  Future<List<PersonalBest>> build() async => _prs;

  @override
  Future<void> refresh() async {
    refreshes();
    onRefresh();
  }
}

class _StubPersonalBestsNotifier extends PersonalBestsNotifier {
  _StubPersonalBestsNotifier(this._items);
  final List<PersonalBest> _items;
  @override
  Future<List<PersonalBest>> build() async => _items;
}

class _FailingPersonalBestsNotifier extends PersonalBestsNotifier {
  static int builds = 0;
  @override
  Future<List<PersonalBest>> build() async {
    builds++;
    throw Exception('PostgrestException: offline');
  }
}

void main() {
  testWidgets('a failed load says so plainly, and Try again reloads', (tester) async {
    _FailingPersonalBestsNotifier.builds = 0;
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [personalBestsProvider.overrideWith(() => _FailingPersonalBestsNotifier())],
        child: const MaterialApp(home: Scaffold(body: PrsView())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text("Couldn't load your PRs"), findsOneWidget);
    expect(find.textContaining('PostgrestException'), findsNothing);

    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(_FailingPersonalBestsNotifier.builds, 2);
  });

  testWidgets('no PRs shows an empty-state card with a log-first-PR action', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          personalBestsProvider.overrideWith(() => _StubPersonalBestsNotifier(const [])),
        ],
        child: const MaterialApp(home: Scaffold(body: PrsView())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(DashboardEmptyStateCard), findsOneWidget);
    expect(find.text('No PRs yet'), findsOneWidget);
    // Wide, New PR beside search is the one way to log.
    expect(find.byKey(const Key('prs_new')), findsOneWidget);
    expect(find.text('Log your first PR'), findsNothing);
  });

  testWidgets('a search with no matches names it and offers to clear it', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          personalBestsProvider.overrideWith(() => _StubPersonalBestsNotifier(_prs)),
        ],
        child: const MaterialApp(home: Scaffold(body: PrsView())),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle();

    expect(find.text('No lifts match "zzz".'), findsOneWidget);
    expect(find.byType(DashboardEmptyStateCard), findsNothing);

    await tester.tap(find.byKey(const Key('prs_no_results_clear')));
    await tester.pumpAndSettle();
    expect(find.byType(PrCard), findsOneWidget);
  });

  testWidgets('tapping the refresh icon calls refresh on the notifier', (tester) async {
    var refreshed = false;
    final notifier = _RecordingPersonalBestsNotifier(() => refreshed = true);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          personalBestsProvider.overrideWith(() => notifier),
        ],
        child: const MaterialApp(home: TrainingScreen(view: TrainingView.prs)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pumpAndSettle();

    expect(refreshed, isTrue);
    expect(notifier.refreshes.count, 1);
  });

  testWidgets('renders PRs and the search field', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          personalBestsProvider.overrideWith(
            () => _RecordingPersonalBestsNotifier(() {}),
          ),
        ],
        child: const MaterialApp(home: TrainingScreen(view: TrainingView.prs)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Training'), findsOneWidget);
    expect(find.text('Back Squat'), findsOneWidget);
    expect(find.byIcon(Icons.refresh), findsOneWidget);
  });

  testWidgets('shows the PR note, clipped to two lines', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          personalBestsProvider.overrideWith(
            () => _RecordingPersonalBestsNotifier(() {}),
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: PrsView())),
      ),
    );
    await tester.pumpAndSettle();

    final noteFinder = find.text('Felt strong, belt only.');
    expect(noteFinder, findsOneWidget);
    expect(tester.widget<Text>(noteFinder).maxLines, 2);
  });

  testWidgets('shows a trend for lifts with three updates and a hint otherwise',
      (tester) async {
    PersonalBest pr(String id, String exerciseId, String name, double kg, DateTime date) =>
        PersonalBest(
          id: id,
          userId: 'u1',
          exerciseId: exerciseId,
          exerciseName: name,
          weightKg: kg,
          reps: 1,
          date: date,
          updatedAt: date,
        );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          personalBestsProvider.overrideWith(
            () => _StubPersonalBestsNotifier([
              pr('1', 'e1', 'Back Squat', 100, DateTime(2026, 1, 1)),
              pr('2', 'e1', 'Back Squat', 105, DateTime(2026, 2, 1)),
              pr('3', 'e1', 'Back Squat', 110, DateTime(2026, 3, 1)),
              pr('4', 'e2', 'Deadlift', 140, DateTime(2026, 1, 1)),
            ]),
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: PrsView())),
      ),
    );
    await tester.pumpAndSettle();

    Finder inCard(String name, Key key) => find.descendant(
          of: find.ancestor(of: find.text(name), matching: find.byType(PrCard)),
          matching: find.byKey(key),
        );

    expect(inCard('Back Squat', const Key('pr_progression_chart')), findsOneWidget);
    expect(inCard('Back Squat', const Key('pr_progression_hint')), findsNothing);
    expect(inCard('Deadlift', const Key('pr_progression_hint')), findsOneWidget);
    expect(inCard('Deadlift', const Key('pr_progression_chart')), findsNothing);
  });
}
