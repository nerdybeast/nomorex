import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nomorex/core/constants/app_constants.dart';

import '../harness.dart';

/// Focus mode, opened from a started workout. The clock runs throughout, so
/// nothing here uses `pumpAndSettle`.
class FocusModePage {
  FocusModePage(this.tester);

  final WidgetTester tester;

  static final openButton = find.byKey(const Key('workout_focus_mode'));
  static final primary = find.byKey(const Key('focus_primary'));
  static final save = find.byKey(const Key('log_set_save'));
  static final exit = find.byKey(const Key('focus_exit'));
  static final finishSave = find.byKey(const Key('finish_save'));
  static Finder showing(String setId) => find.byKey(ValueKey('focus_set_$setId'));
  static Finder logChip(String setId) => find.byKey(ValueKey('set_log_$setId'));

  Future<void> _tap(Finder target) async {
    await waitFor(tester, target);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.tap(target);
    await tester.pump();
  }

  Future<void> openWorkout(String workoutId) async {
    GoRouter.of(tester.element(find.byType(Scaffold).first)).go(AppConstants.routeWorkoutDetail(workoutId));
    await waitFor(tester, openButton);
  }

  Future<void> enter({required String expectSet}) async {
    await _tap(openButton);
    await waitFor(tester, showing(expectSet));
  }

  /// Logs the set on screen as prescribed, through the log sheet, and waits for [then].
  Future<void> logAndExpect(Finder then) async {
    await _tap(primary);
    await _tap(save);
    await waitFor(tester, then);
  }

  Future<void> leave() async {
    await _tap(exit);
    await waitForAbsent(tester, primary);
  }
}
