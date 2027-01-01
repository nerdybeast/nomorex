import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../harness.dart';

/// The AI import flow: the entry point in the sidebar's "New" menu, the
/// one-time notice, and the screen for choosing files above "Your imports".
/// Nothing here picks a file or starts an import, so no model is ever called.
class AiImportPage {
  AiImportPage(this.tester);

  final WidgetTester tester;

  static final newButton = find.byKey(const Key('shell_new'));
  static final entry = find.byKey(const Key('ai_import_entry'));
  static final notice = find.byKey(const Key('ai_import_notice'));
  static final chooseImages = find.byKey(const Key('ai_import_choose_images'));
  static final choosePdf = find.byKey(const Key('ai_import_choose_pdf'));
  static final useOwnKey = find.byKey(const Key('ai_import_use_own_key'));
  static final history = find.byKey(const Key('ai_import_history'));
  static final _noticeOrFiles = find.byWidgetPredicate(
    (w) => w.key == const Key('ai_import_notice') || w.key == const Key('ai_import_choose_images'),
  );

  /// Opens "New", taps the import entry and waits for the screen's own check
  /// to finish. The entry appears once the import limits have loaded.
  Future<void> open() async {
    await waitFor(tester, newButton);
    await tester.tap(newButton);
    await tester.pumpAndSettle();
    // An open menu keeps the entries it opened with, so one opened before the
    // limits loaded has to be opened again.
    for (var i = 0; i < 20 && entry.evaluate().isEmpty; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      await tester.tap(newButton);
      await tester.pumpAndSettle();
    }
    await waitFor(tester, entry);
    await tester.tap(entry);
    await waitFor(tester, _noticeOrFiles);
    await tester.pumpAndSettle();
  }

  /// Whether the one-time notice is showing. It only shows until the test
  /// user first accepts it, so a stack that wasn't freshly reset skips it.
  bool get noticeShown => notice.evaluate().isNotEmpty;

  Future<void> declineNotice() async {
    await tester.tap(find.byKey(const Key('ai_import_notice_decline')));
    await waitForAbsent(tester, notice);
    await tester.pumpAndSettle();
  }

  Future<void> acceptNotice() async {
    await tester.tap(find.byKey(const Key('ai_import_notice_accept')));
    await waitFor(tester, chooseImages);
    await tester.pumpAndSettle();
  }

  /// The file choices, with the list of the user's imports below them.
  Future<void> expectFileChoices() async {
    await waitFor(tester, chooseImages);
    expect(choosePdf, findsOneWidget);
    expect(notice, findsNothing);
    await waitFor(tester, history);
  }

  /// True when this device already has a key saved, so the screen reads with
  /// it rather than offering the hosted path. A developer's Mac can, since
  /// the keychain outlives the app; CI never does.
  bool get usingOwnKey => find.textContaining('· your key').evaluate().isNotEmpty;

  /// Follows "Use your own key" from the file choices to the
  /// AI assistant settings, waiting on [settingsLoaded].
  Future<void> openOwnKeySettings(Finder settingsLoaded) async {
    await waitFor(tester, useOwnKey);
    await tester.tap(useOwnKey);
    await waitFor(tester, settingsLoaded);
    await tester.pumpAndSettle();
  }

  Future<void> close() async {
    await tester.tap(find.byTooltip('Back'));
    await waitForAbsent(tester, chooseImages);
    await tester.pumpAndSettle();
  }
}
