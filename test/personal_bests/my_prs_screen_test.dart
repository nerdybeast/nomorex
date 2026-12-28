import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nomorex/features/shell/nav_section.dart';
import 'package:nomorex/features/training/screens/training_screen.dart';
import 'package:nomorex/features/ai/providers/ai_import_path_provider.dart';
import 'package:nomorex/features/personal_bests/models/personal_best.dart';
import 'package:nomorex/features/personal_bests/providers/personal_bests_provider.dart';
import 'package:nomorex/features/personal_bests/screens/prs_view.dart';
import 'package:nomorex/shared/widgets/dashboard_empty_state_card.dart';
import 'package:nomorex/features/personal_bests/widgets/max_card.dart';
import 'package:nomorex/features/profile/providers/profile_provider.dart';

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

    expect(find.text("Couldn't load your maxes"), findsOneWidget);
    expect(find.textContaining('PostgrestException'), findsNothing);

    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(_FailingPersonalBestsNotifier.builds, 2);
  });

  testWidgets('no maxes shows an empty-state card', (tester) async {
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
    expect(find.text('No maxes yet'), findsOneWidget);
    // Wide, New PR beside search is the one way to log.
    expect(find.byKey(const Key('prs_new')), findsOneWidget);
    expect(find.text('Log your first PR'), findsNothing);
  });

  testWidgets('no maxes leads with importing them while imports are on', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          personalBestsProvider.overrideWith(() => _StubPersonalBestsNotifier(const [])),
          aiImportAvailableProvider.overrideWithValue(true),
        ],
        child: const MaterialApp(home: Scaffold(body: PrsView())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Bring your PRs with you'), findsOneWidget);
    expect(find.byKey(const Key('prs_start_import')), findsOneWidget);
    expect(find.byType(DashboardEmptyStateCard), findsNothing);
  });

  testWidgets("What's the difference? sits above the cards and opens the explanation", (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          personalBestsProvider.overrideWith(() => _StubPersonalBestsNotifier(_prs)),
        ],
        child: const MaterialApp(home: Scaffold(body: PrsView())),
      ),
    );
    await tester.pumpAndSettle();

    final link = find.byKey(const Key('max_vs_pr_link'));
    expect(tester.getBottomLeft(link).dy, lessThanOrEqualTo(tester.getTopLeft(find.byType(MaxCard)).dy));
    await tester.tap(link);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('max_vs_pr_info')), findsOneWidget);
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
    expect(find.byType(MaxCard), findsOneWidget);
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

  PersonalBest pb(
    String id,
    double kg,
    DateTime date, {
    int reps = 1,
    MaxKind kind = MaxKind.record,
    String exerciseId = 'e1',
    String name = 'Back Squat',
  }) =>
      PersonalBest(
        id: id,
        userId: 'u1',
        exerciseId: exerciseId,
        exerciseName: name,
        weightKg: kg,
        reps: reps,
        date: date,
        updatedAt: date,
        kind: kind,
      );

  final today = DateTime.now();

  Text card(WidgetTester tester, String key) => tester.widget<Text>(find.byKey(Key(key)));
  String text(WidgetTester tester, String key) {
    final t = card(tester, key);
    return t.data ?? t.textSpan!.toPlainText();
  }

  testWidgets('shows the all-time PR large and the current max beneath it', (tester) async {
    await pumpView(tester, _StubPersonalBestsNotifier([
          pb('1', 140, DateTime(2024, 3, 12)),
          pb('2', 120, today, kind: MaxKind.current),
        ]));
    await tester.pumpAndSettle();

    expect(text(tester, 'max_card_pr'), '140 kg');
    expect(find.text('1 rep · Mar 12, 2024'), findsOneWidget);
    expect(text(tester, 'max_card_current'), startsWith('Current max 120 kg · '));
    expect(find.byKey(const Key('max_card_stale')), findsNothing);
  });

  testWidgets('a multi-rep PR gives an estimated current max', (tester) async {
    await pumpView(tester, _StubPersonalBestsNotifier([pb('1', 100, today, reps: 5)]));
    await tester.pumpAndSettle();

    expect(text(tester, 'max_card_pr'), '100 kg');
    // Brzycki: 100 × 36 / 32 = 112.5.
    expect(text(tester, 'max_card_current'), startsWith('Current max 112.5 kg (est.)'));
  });

  testWidgets('a current max that is the PR says so', (tester) async {
    await pumpView(tester, _StubPersonalBestsNotifier([
          pb('1', 100, today.subtract(const Duration(days: 30))),
          pb('2', 110, today),
        ]));
    await tester.pumpAndSettle();

    expect(text(tester, 'max_card_current'), 'Current max is the same');
  });

  testWidgets('a PR past the reps a max can be estimated from still gets a card', (tester) async {
    await pumpView(tester, _StubPersonalBestsNotifier([pb('1', 60, today, reps: 15)]));
    await tester.pumpAndSettle();

    expect(text(tester, 'max_card_pr'), '60 kg');
    expect(text(tester, 'max_card_current'), 'No current max');
  });

  testWidgets('Yes to an estimate keeps it an estimate, never a PR', (tester) async {
    final notifier = _SavingPersonalBestsNotifier([
      pb('1', 140, DateTime(2024, 3, 12)),
      pb('2', 150, DateTime(2025, 3, 12), kind: MaxKind.fromWorkout),
    ]);
    await pumpView(tester, notifier);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('max_card_keep')));
    await tester.pumpAndSettle();

    expect(notifier.saved.single.kind, MaxKind.fromWorkout);
    expect(text(tester, 'max_card_pr'), '140 kg');
  });

  testWidgets('a max older than 12 weeks asks whether it still holds', (tester) async {
    await pumpView(tester, _StubPersonalBestsNotifier([
          pb('1', 100, today.subtract(const Duration(days: 85))),
          pb('2', 90, today, exerciseId: 'e2', name: 'Snatch'),
        ]));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('max_card_stale')), findsOneWidget);
    expect(find.text('Set 2 months ago. Still right?'), findsOneWidget);
  });

  testWidgets('Yes keeps the max as today\'s current max, with Undo', (tester) async {
    final notifier = _SavingPersonalBestsNotifier([pb('1', 100, DateTime(2025, 1, 1))]);
    await pumpView(tester, notifier);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('max_card_keep')));
    await tester.pumpAndSettle();

    expect(notifier.saved.single.kind, MaxKind.current);
    expect(notifier.saved.single.weightKg, 100);
    expect(find.byKey(const Key('max_card_stale')), findsNothing);
    expect(find.text('Kept as your current max for Back Squat'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(notifier.deleted, ['new-1']);
    expect(find.byKey(const Key('max_card_stale')), findsOneWidget);
  });

  testWidgets('Update opens the sheet, which saves a current max', (tester) async {
    final notifier = _SavingPersonalBestsNotifier([pb('1', 140, DateTime(2024, 3, 12))]);
    await pumpView(tester, notifier);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('max_card_update')));
    await tester.pumpAndSettle();
    expect(find.text('Update current max'), findsOneWidget);
    // Starts from the current max; the preview shows what 80% becomes.
    expect(find.textContaining('112 kg', findRichText: true), findsOneWidget);

    await tester.enterText(find.descendant(of: find.byKey(const Key('update_max_weight')), matching: find.byType(TextField)), '120');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('update_max_save')));
    await tester.pumpAndSettle();

    expect(notifier.saved.single.kind, MaxKind.current);
    expect(notifier.saved.single.weightKg, 120);
    expect(find.text('Update current max'), findsNothing);
    expect(text(tester, 'max_card_current'), startsWith('Current max 120 kg'));
    expect(text(tester, 'max_card_pr'), '140 kg');
  });
}

/// Keeps what it's asked to save in memory, so the view shows it.
class _SavingPersonalBestsNotifier extends PersonalBestsNotifier {
  _SavingPersonalBestsNotifier(this._items);
  final List<PersonalBest> _items;
  final saved = <PersonalBest>[];
  final deleted = <String>[];

  @override
  Future<List<PersonalBest>> build() async => [..._items];

  @override
  Future<String?> addPr({
    required String exerciseId,
    required double weightKg,
    required int reps,
    required DateTime date,
    String? notes,
    MaxKind kind = MaxKind.record,
    bool setsCurrentMax = true,
    DateTime? currentMaxOn,
    String? sourceWorkoutSetId,
  }) async {
    final pr = PersonalBest(
      id: 'new-${saved.length + 1}',
      userId: 'u1',
      exerciseId: exerciseId,
      exerciseName: _items.first.exerciseName,
      weightKg: weightKg,
      reps: reps,
      date: date,
      updatedAt: DateTime.now(),
      kind: kind,
    );
    saved.add(pr);
    _items.add(pr);
    state = AsyncData([..._items]);
    return pr.id;
  }

  @override
  Future<void> deletePr(String id) async {
    deleted.add(id);
    _items.removeWhere((p) => p.id == id);
    state = AsyncData([..._items]);
  }
}

Future<void> pumpView(WidgetTester tester, PersonalBestsNotifier notifier) => tester.pumpWidget(
      ProviderScope(
        overrides: [
          personalBestsProvider.overrideWith(() => notifier),
          unitPreferenceProvider.overrideWithValue('kg'),
        ],
        child: const MaterialApp(home: Scaffold(body: PrsView())),
      ),
    );
