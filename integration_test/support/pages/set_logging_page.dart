import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nomorex/core/constants/app_constants.dart';

import '../harness.dart';

/// A live workout's log chips and Log set sheet, and the Finish screen.
///
/// A live session shows a running timer, so nothing here waits for
/// `pumpAndSettle`: it pumps until what it needs is on screen.
class SetLoggingPage {
  SetLoggingPage(this.tester);

  final WidgetTester tester;

  static Finder logChip(String setId) => find.byKey(ValueKey('set_log_$setId'));
  static Finder field(String key) => find.byKey(Key(key));
  static final save = find.byKey(const Key('log_set_save'));
  static final finishSave = find.byKey(const Key('finish_save'));
  static final needsScore = find.byKey(const Key('finish_needs_score'));

  Future<void> _settle() async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> _tap(Finder target) async {
    await waitFor(tester, target);
    await tester.ensureVisible(target);
    await _settle();
    await tester.tap(target);
    await _settle();
  }

  Future<void> _go(String path) async {
    GoRouter.of(tester.element(find.byType(Scaffold).first)).go(path);
    await _settle();
  }

  Future<void> openWorkout(String workoutId, {required String firstSetId}) async {
    await _go(AppConstants.routeWorkoutDetail(workoutId));
    await waitFor(tester, logChip(firstSetId));
  }

  /// Opens [setId]'s Log set sheet, types [values] into its fields (by key,
  /// e.g. `log_set_time`), and saves, waiting for the sheet to close.
  Future<void> logSet(String setId, {Map<String, String> values = const {}}) async {
    await _tap(logChip(setId));
    await waitFor(tester, save);
    for (final e in values.entries) {
      final input = find.descendant(of: field(e.key), matching: find.byType(TextField));
      await waitFor(tester, input);
      await tester.ensureVisible(input);
      await tester.enterText(input, e.value);
      await tester.pump();
    }
    await _tap(save);
    await waitForAbsent(tester, save);
  }

  /// Pushed over the workout, as its Finish button does: saving pops back
  /// to it.
  Future<void> openFinish(String workoutId) async {
    GoRouter.of(tester.element(find.byType(Scaffold).first)).push(AppConstants.routeWorkoutFinish(workoutId));
    await _settle();
    await waitFor(tester, finishSave);
  }

  /// Saves the Finish screen and waits for it to close.
  Future<void> finish() async {
    await _tap(finishSave);
    await waitForAbsent(tester, finishSave);
  }
}
