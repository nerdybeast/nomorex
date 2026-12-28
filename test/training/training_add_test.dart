import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nomorex/core/constants/app_constants.dart';
import 'package:nomorex/features/ai/providers/ai_import_path_provider.dart';
import 'package:nomorex/features/community/models/community_tab_request.dart';
import 'package:nomorex/features/training/widgets/training_add.dart';
import 'package:nomorex/features/training/widgets/training_search.dart';
import 'package:nomorex/shared/widgets/archived_toggle.dart';

/// The add control in a search row like the Training views', beside the widest
/// Archived toggle, with routes that name where each way leads.
Future<List<CommunityTab?>> _pump(WidgetTester tester, TrainingAddKind kind, Size size, {bool importable = true}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final asked = <CommunityTab?>[];
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => Scaffold(
          body: Row(
            children: [
              Expanded(
                child: TrainingSearchField(
                  keyPrefix: kind.keyPrefix,
                  controller: TextEditingController(),
                  hint: 'Search…',
                  onChanged: (_) {},
                ),
              ),
              ArchivedToggle(selected: false, count: 12, onChanged: (_) {}),
              TrainingAddControls(kind: kind),
            ],
          ),
        ),
      ),
      GoRoute(path: AppConstants.routeAiImport, builder: (_, s) => Text('import ${s.uri.queryParameters['type']}')),
      GoRoute(path: kind.newRoute, builder: (_, _) => const Text('new-screen')),
      GoRoute(
        path: AppConstants.routeCommunity,
        builder: (_, state) {
          asked.add((state.extra as CommunityTabRequest?)?.tab);
          return const Text('community-screen');
        },
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [aiImportAvailableProvider.overrideWithValue(importable)],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return asked;
}

void main() {
  const phone = Size(390, 844);

  testWidgets("a workout's Find in Community asks for the Workouts tab", (tester) async {
    final asked = await _pump(tester, TrainingAddKind.workout, phone);
    await tester.tap(find.byKey(const Key('workouts_add')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Find in Community'));
    await tester.pumpAndSettle();

    expect(asked, contains(CommunityTab.workouts));
  });

  testWidgets("a PR's + offers adding one or importing them, with PRs chosen", (tester) async {
    await _pump(tester, TrainingAddKind.pr, phone);
    await tester.tap(find.byKey(const Key('prs_add')));
    await tester.pumpAndSettle();
    expect(find.text('Add a PR'), findsOneWidget);
    expect(find.text('Find in Community'), findsNothing);

    await tester.tap(find.text('Import PRs'));
    await tester.pumpAndSettle();
    expect(find.text('import prs'), findsOneWidget);
  });

  testWidgets('wide, Import PRs sits beside New PR', (tester) async {
    await _pump(tester, TrainingAddKind.pr, const Size(900, 800));
    await tester.tap(find.byTooltip('Import PRs'));
    await tester.pumpAndSettle();
    expect(find.text('import prs'), findsOneWidget);
  });

  testWidgets("a PR's + goes straight to logging one when imports are off", (tester) async {
    await _pump(tester, TrainingAddKind.pr, phone, importable: false);
    await tester.tap(find.byKey(const Key('prs_add')));
    await tester.pumpAndSettle();

    expect(find.text('new-screen'), findsOneWidget);
  });

  testWidgets('the search row fits a narrow phone and the narrowest wide layout', (tester) async {
    for (final size in const [Size(320, 640), Size(600, 800)]) {
      for (final kind in TrainingAddKind.values) {
        await _pump(tester, kind, size);
        expect(tester.takeException(), isNull, reason: '$kind at $size');
      }
    }
  });
}
