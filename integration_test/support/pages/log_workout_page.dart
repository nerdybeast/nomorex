import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../harness.dart';

/// "Log a finished workout": the exercises and sets, then the save page.
class LogWorkoutPage {
  LogWorkoutPage(this.tester);

  final WidgetTester tester;

  static final addExercise = find.byKey(const Key('log_workout_add_exercise'));
  static final next = find.byKey(const Key('log_workout_next'));
  static final addSets = find.byKey(const Key('set_editor_add'));
  static final save = find.byKey(const Key('logged_save'));
  static final saved = find.byKey(const Key('logged_workout_saved'));

  Future<void> _tap(Finder finder) async {
    await waitFor(tester, finder);
    await tester.ensureVisible(finder.first);
    await tester.pumpAndSettle();
    await tester.tap(finder.first);
    await tester.pumpAndSettle();
  }

  /// Creates a custom exercise called [name] from the picker and picks it,
  /// which opens its Add sets sheet.
  Future<void> createExercise(String name) async {
    await _tap(addExercise);
    final search = find.byKey(const Key('exercise_picker_search'));
    await waitFor(tester, search);
    await tester.enterText(search, name);
    await tester.pumpAndSettle();
    await _tap(find.byKey(const Key('exercise_picker_create')));
    await waitFor(tester, addSets);
  }

  /// Adds two sets at the weight's first step up, with "1" more left after the
  /// last.
  Future<void> addTwoSets() async {
    await _tap(find.bySemanticsLabel('Increase Sets'));
    await _tap(find.bySemanticsLabel(RegExp(r'^Increase Weight')));
    await _tap(find.byKey(const Key('set_editor_effort_1')));
    await tester.tap(addSets);
    await waitForAbsent(tester, addSets);
  }

  Future<void> goToSave() async {
    await _tap(next);
    await waitFor(tester, save);
  }

  Future<void> fill({required String title, required String sessionNotes}) async {
    await tester.enterText(find.byKey(const Key('logged_title')), title);
    await tester.enterText(find.byKey(const Key('logged_session_notes')), sessionNotes);
    await tester.pumpAndSettle();
  }

  Future<void> chooseYesterday() async {
    await _tap(find.byKey(const Key('logged_date')));
    await _tap(find.byKey(const ValueKey('action_Yesterday')));
  }

  /// From a planned workout's own screen to its save page.
  Future<void> alreadyDidThis() async {
    await _tap(find.byKey(const Key('workout_already_done')));
    await waitFor(tester, save);
  }

  /// Skips the planned set at [index] of the page, through its log sheet.
  Future<void> skipSet(int index) async {
    final row = find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('finish_set_')).at(index);
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    await _tap(find.text('Skip set'));
    await waitFor(tester, find.text('Skipped'));
  }

  Future<void> submit() async {
    await _tap(save);
    await waitFor(tester, saved);
  }

  /// Opens the saved session from the message that says it was saved.
  Future<void> viewSaved(String title) async {
    await tester.tap(find.widgetWithText(SnackBarAction, 'View'));
    await waitFor(tester, find.text(title));
  }
}
