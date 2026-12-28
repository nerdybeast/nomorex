import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nomorex/features/personal_bests/widgets/max_card.dart';

import '../harness.dart';

/// Training's Maxes view at `/shell/training/prs`.
class MyPrsPage {
  MyPrsPage(this.tester);

  final WidgetTester tester;

  /// The PRs view's search field, which only it has.
  static final search = find.byKey(const Key('prs_search'));

  Future<void> waitUntilLoaded() => waitFor(tester, search);

  /// Asserts the authenticated PR query actually resolved.
  ///
  /// Deliberately does not assert the list is empty: file execution order
  /// across the suite isn't guaranteed, so a test that added a PR may already
  /// have run. What matters here is that the screen reached a data state
  /// rather than the error branch.
  Future<void> expectLoadedWithoutError() async {
    await waitUntilLoaded();

    final empty = find.byKey(const Key('prs_empty'));
    final cards = find.byType(MaxCard);
    final deadline = DateTime.now().add(const Duration(seconds: 30));
    while (DateTime.now().isBefore(deadline)) {
      await tester.pump(const Duration(milliseconds: 100));
      if (empty.evaluate().isNotEmpty || cards.evaluate().isNotEmpty) {
        expect(find.text("Couldn't load your maxes"), findsNothing);
        return;
      }
    }
    fail('My PRs never reached a data state (still loading, or errored)');
  }

  /// Asserts a card for [exerciseName] is present.
  ///
  /// Presence, not count — the suite must stay green on a second run against a
  /// stack that was not freshly reset.
  Future<void> expectPrCard(String exerciseName) async {
    final card = find.widgetWithText(MaxCard, exerciseName);
    await waitFor(tester, card);
    expect(card, findsWidgets);
  }

  /// Opens [exerciseName]'s PR history from its card.
  Future<void> openHistory(String exerciseName) async {
    final card = find.widgetWithText(MaxCard, exerciseName);
    await tester.ensureVisible(card.first);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: card.first, matching: find.text(exerciseName)));
    await waitFor(tester, find.byKey(const Key('pr_history_all_time')));
  }

  /// A PR just saved is the current max too, and heads the history.
  Future<void> expectHistoryWithSameCurrentMax() async {
    await waitFor(tester, find.textContaining('Same as your PR'));
    expect(find.text('Every time you beat your best'), findsOneWidget);
  }
}
