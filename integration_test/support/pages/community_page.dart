import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nomorex/shared/widgets/summary_card.dart';

import '../harness.dart';

/// The Community tab and its read-only workout/program previews, including the
/// "Save to my …" / "Start …" actions that copy public content into the
/// viewer's own library.
class CommunityPage {
  CommunityPage(this.tester);

  final WidgetTester tester;

  static final programsTab = find.byKey(const Key('community_tab_programs'));
  static final workoutsTab = find.byKey(const Key('community_tab_workouts'));
  static final search = find.byKey(const Key('community_search'));

  static final saveWorkout = find.byKey(const Key('community_workout_save'));
  static final startWorkout = find.byKey(const Key('community_workout_start'));
  static final saveProgram = find.byKey(const Key('community_program_save'));
  static final startProgram = find.byKey(const Key('community_program_start'));

  Future<void> waitUntilLoaded() => waitFor(tester, search);

  /// Filters the [tab] by [title] and opens the matching card.
  Future<void> _open(Finder tab, String title) async {
    await waitUntilLoaded();
    await tester.tap(tab);
    await tester.pumpAndSettle();
    await tester.enterText(search, title);
    await tester.pump();
    // The search field also renders [title]; the list row is what we want.
    // Rows share one bordered container now, so match the row widget rather
    // than a per-item Card.
    final card = find.widgetWithText(SummaryCard, title);
    await waitFor(tester, card);
    await tester.tap(card.first);
    await tester.pumpAndSettle();
  }

  Future<void> openWorkout(String title) async {
    await _open(workoutsTab, title);
    await waitFor(tester, saveWorkout);
  }

  Future<void> openProgram(String title) async {
    await _open(programsTab, title);
    await waitFor(tester, saveProgram);
  }

  Future<void> _tap(Finder button) async {
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pump();
  }

  /// Saves the open workout and waits for the confirmation SnackBar.
  Future<void> saveOpenWorkout() async {
    await _tap(saveWorkout);
    await waitFor(tester, find.text('Saved to your workouts'));
  }

  /// Starts the open workout; lands in the copy's in-progress session.
  Future<void> startOpenWorkout() async {
    await _tap(startWorkout);
    // The status line sits at the top of the screen, so it is always built.
    // The Pause button is the last child of a lazy ListView and isn't built
    // until it's near the viewport.
    await waitFor(tester, find.text('In progress'));
  }

  /// Saves the open program and waits for the confirmation SnackBar.
  Future<void> saveOpenProgram() async {
    await _tap(saveProgram);
    await waitFor(tester, find.text('Saved to your programs'));
  }

  static final _skipMaxCheckIn = find.byKey(const Key('max_check_skip'));
  static final _copiedBadge = find.byKey(const Key('copied_from_badge'));

  /// Starts the open program from today (the dialog's default date).
  ///
  /// A program whose percentage sets need a max the lifter doesn't have (or
  /// has an old one for) first asks to check them (#232). Whether it does
  /// depends on what earlier tests saved, so this waits for either the
  /// check-in or the run, and skips the check-in when it shows.
  Future<void> startOpenProgram() async {
    await _tap(startProgram);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Start'));
    await tester.pump();
    await waitFor(tester, find.byWidgetPredicate((_) => _skipMaxCheckIn.evaluate().isNotEmpty || _copiedBadge.evaluate().isNotEmpty));
    if (_skipMaxCheckIn.evaluate().isNotEmpty) {
      await tester.ensureVisible(_skipMaxCheckIn);
      await tester.pumpAndSettle();
      await tester.tap(_skipMaxCheckIn);
      await tester.pump();
    }
  }

  /// Taps the SnackBar's "View" action to open the copy just saved.
  Future<void> viewSavedCopy() async {
    final view = find.text('View');
    await waitFor(tester, view);
    // The SnackBar is found as soon as it's built, while it's still sliding in
    // (250 ms), and a tap then lands where it isn't yet: let it arrive first.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(view);
    await tester.pumpAndSettle();
  }
}
