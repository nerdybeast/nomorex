import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nomorex/core/theme/app_theme.dart';
import 'package:nomorex/features/ai/models/ai_import_limits.dart';
import 'package:nomorex/features/ai/providers/ai_import_intake_provider.dart';
import 'package:nomorex/features/shell/app_shell.dart';
import 'package:nomorex/features/ai/core/ai_key_store.dart';
import '../ai/core/ai_fakes.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The phone shell's bottom bar and its New sheet. The sidebar's New menu is in
/// app_sidebar_test.
Future<void> _pump(WidgetTester tester, {bool importEnabled = true}) {
  Widget page(String label) => Scaffold(body: Text('$label page'));
  final router = GoRouter(
    initialLocation: '/shell/home',
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => AppShell(shell: shell),
        branches: [
          for (final (path, label) in [
            ('/shell/home', 'Home'),
            ('/shell/training', 'Training'),
            ('/shell/community', 'Community'),
          ])
            StatefulShellBranch(routes: [GoRoute(path: path, builder: (_, _) => page(label))]),
        ],
      ),
      for (final (path, label) in [
        ('/prs/add', 'Add PR'),
        ('/workouts/new', 'New workout'),
        ('/workouts/log', 'Log'),
        ('/programs/new', 'New program'),
        ('/ai-import', 'Import'),
      ])
        GoRoute(path: path, builder: (_, _) => page(label)),
    ],
  );
  return tester.pumpWidget(ProviderScope(
    overrides: [
      // A device that can store keys counts as able to import (it offers
      // the settings), so "switched off" here also means it can't.
      aiKeyStoreProvider.overrideWithValue(FakeAiKeyStore(failing: !importEnabled)),
      aiImportLimitsProvider.overrideWith(
        (ref) async => AiImportLimits(
          maxImages: 10,
          maxPdfPages: 10,
          maxImageBytes: 1,
          maxPdfBytes: 1,
          enabled: importEnabled,
        ),
      ),
    ],
    child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
  ));
}

void main() {
  // The AI settings read the provider choice from preferences.
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> openSheet(WidgetTester tester, {bool importEnabled = true}) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _pump(tester, importEnabled: importEnabled);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('shell_new')));
    await tester.pumpAndSettle();
  }

  testWidgets('the New sheet offers import while it is on, and opens it', (tester) async {
    await openSheet(tester);
    for (final entry in ['New personal best', 'New workout', 'Log a finished workout', 'New program']) {
      expect(find.widgetWithText(ListTile, entry), findsOneWidget);
    }
    expect(find.widgetWithText(ListTile, 'Import'), findsOneWidget);

    await tester.tap(find.byKey(const Key('ai_import_entry')));
    await tester.pumpAndSettle();
    expect(find.text('Import page'), findsOneWidget);
  });

  testWidgets('the New sheet says what logging a finished workout is, and opens it', (tester) async {
    await openSheet(tester);
    expect(find.text('Already trained? Add what you did.'), findsOneWidget);
    await tester.tap(find.widgetWithText(ListTile, 'Log a finished workout'));
    await tester.pumpAndSettle();
    expect(find.text('Log page'), findsOneWidget);
  });

  testWidgets('the New sheet leaves out import while imports are switched off', (tester) async {
    await openSheet(tester, importEnabled: false);
    expect(find.widgetWithText(ListTile, 'New program'), findsOneWidget);
    expect(find.byKey(const Key('ai_import_entry')), findsNothing);
  });

  testWidgets('the bottom bar is Home, Training, Community and New, with no FAB over the page', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _pump(tester);
    await tester.pumpAndSettle();

    expect(find.byType(FloatingActionButton), findsNothing);
    for (final label in ['Home', 'Training', 'Community', 'New']) {
      expect(find.bySemanticsLabel(label), findsOneWidget, reason: '$label in the bar');
    }
    // Same row as the tabs.
    expect(
      tester.getCenter(find.byKey(const Key('shell_new'))).dy,
      tester.getCenter(find.bySemanticsLabel('Home')).dy,
    );
  });

  testWidgets('the bar fits a narrow phone without overflowing', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _pump(tester);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.bySemanticsLabel('Community'), findsOneWidget);
  });
}
