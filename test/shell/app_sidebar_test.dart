import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nomorex/core/theme/app_theme.dart';
import 'package:nomorex/features/admin/providers/current_roles_provider.dart';
import 'package:nomorex/features/ai/models/ai_import_limits.dart';
import 'package:nomorex/features/ai/providers/ai_import_intake_provider.dart';
import 'package:nomorex/features/auth/providers/auth_provider.dart';
import 'package:nomorex/features/profile/providers/profile_provider.dart';
import 'package:nomorex/features/programs/models/program_instance.dart';
import 'package:nomorex/features/programs/providers/program_instances_list_provider.dart';
import 'package:nomorex/features/programs/utils/program_stats.dart';
import 'package:nomorex/features/shell/app_frame.dart';
import 'package:nomorex/features/shell/widgets/breadcrumb_title.dart';
import 'package:nomorex/features/workouts/models/workout.dart';
import 'package:nomorex/features/workouts/providers/in_progress_workouts_provider.dart';
import 'package:nomorex/shared/widgets/responsive_layout.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nomorex/features/ai/core/ai_key_store.dart';
import 'package:nomorex/features/ai/models/ai_import_job.dart';
import 'package:nomorex/features/ai/models/import_list_item.dart';
import 'package:nomorex/features/ai/providers/ai_import_history_provider.dart';
import '../ai/core/ai_fakes.dart';

class _Workouts extends InProgressWorkoutsNotifier {
  _Workouts(this.items);
  final List<Workout> items;
  @override
  Future<List<Workout>> build() async => items;
}

class _Instances extends CurrentProgramInstancesNotifier {
  _Instances(this.items);
  final List<ProgramInstance> items;
  @override
  Future<List<ProgramInstance>> build() async => items;
}

Widget _page(String label, {Widget? title}) => Scaffold(
      appBar: AppBar(title: title ?? Text('$label bar')),
      body: Text('$label page'),
    );

Future<void> _pump(WidgetTester tester, {
  String initial = '/shell/home',
  Set<String> roles = const {},
  bool importEnabled = true,
  List<Workout> workouts = const [],
  List<ProgramInstance> instances = const [],
  List<ImportListItem> imports = const [],
}) {
  final router = GoRouter(
    initialLocation: initial,
    routes: [
      ShellRoute(
        builder: (context, state, child) => AppFrame(location: state.uri.path, child: child),
        routes: [
          for (final (path, label) in [
            ('/shell/home', 'Home'),
            ('/shell/training/programs', 'Programs'),
            ('/shell/training/workouts', 'Workouts'),
            ('/shell/training/prs', 'Maxes'),
            ('/shell/community', 'Community'),
            ('/admin', 'Admin'),
            ('/prs/add', 'Add PR'),
            ('/workouts/new', 'New workout'),
            ('/programs/new', 'New program'),
            ('/ai-import', 'Import'),
          ])
            GoRoute(path: path, builder: (_, _) => _page(label)),
          // As in the app, the bare Training tab opens a view.
          GoRoute(path: '/shell/training', redirect: (_, _) => '/shell/training/programs'),
          GoRoute(
            path: '/programs/:id',
            builder: (_, _) => _page(
              'Program detail',
              title: const BreadcrumbTitle(title: 'Program', current: 'ZT 6 Week Program'),
            ),
          ),
          GoRoute(
            path: '/profile',
            builder: (context, _) => Scaffold(
              appBar: AppBar(
                automaticallyImplyLeading: showsBackForSidebarDestination(context),
                title: const Text('Profile bar'),
              ),
              body: const Text('Profile page'),
            ),
          ),
          GoRoute(path: '/program-instances/:id', builder: (_, _) => _page('Run')),
          GoRoute(path: '/workouts/:id', builder: (_, _) => _page('Session')),
          GoRoute(path: '/ai-import/review/:jobId', builder: (_, _) => _page('Import review')),
        ],
      ),
    ],
  );
  return tester.pumpWidget(ProviderScope(
    overrides: [
      inProgressWorkoutsProvider.overrideWith(() => _Workouts(workouts)),
      currentProgramInstancesProvider.overrideWith(() => _Instances(instances)),
      activeImportsProvider.overrideWithValue(imports),
      currentUserRolesProvider.overrideWith((ref) async => roles),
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
      currentAuthUserProvider.overrideWithValue(null),
      displayNameProvider.overrideWithValue('Pat Lifter'),
    ],
    child: MaterialApp.router(theme: AppTheme.dark(), routerConfig: router),
  ));
}

void _setWidth(WidgetTester tester, double width) {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

final _sidebar = find.byKey(const Key('app_sidebar'));
Finder _inSidebar(String text) => find.descendant(of: _sidebar, matching: find.text(text));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a laptop window shows the expanded sidebar, and its sections navigate', (tester) async {
    _setWidth(tester, 1280);
    await _pump(tester);
    await tester.pumpAndSettle();

    expect(tester.getSize(_sidebar).width, 232);
    for (final label in ['Home', 'Training', 'Community']) {
      expect(_inSidebar(label), findsOneWidget);
    }
    // Programs, workouts and PRs live under Training now.
    for (final label in ['Programs', 'Workouts', 'My PRs']) {
      expect(_inSidebar(label), findsNothing);
    }
    expect(find.byTooltip('Collapse sidebar'), findsOneWidget);

    await tester.tap(_inSidebar('Training'));
    await tester.pumpAndSettle();
    expect(find.text('Programs page'), findsOneWidget);
  });

  testWidgets('screen readers can reach the sidebar beside a page', (tester) async {
    final semantics = tester.ensureSemantics();
    _setWidth(tester, 1280);
    await _pump(tester, initial: '/programs/p1');
    await tester.pumpAndSettle();

    // Each page's route barrier would otherwise hide the sidebar, which is
    // painted before it.
    expect(find.bySemanticsLabel('Training'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('^Profile, Pat Lifter')), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a tablet window opens collapsed, and the toggle expands and collapses it', (tester) async {
    _setWidth(tester, 800);
    await _pump(tester);
    await tester.pumpAndSettle();

    expect(tester.getSize(_sidebar).width, 76);
    await tester.tap(find.byTooltip('Expand sidebar'));
    await tester.pumpAndSettle();
    expect(tester.getSize(_sidebar).width, 232);

    await tester.tap(find.byTooltip('Collapse sidebar'));
    await tester.pumpAndSettle();
    expect(tester.getSize(_sidebar).width, 76);
  });

  testWidgets('a phone window has no sidebar', (tester) async {
    _setWidth(tester, 400);
    await _pump(tester);
    await tester.pumpAndSettle();

    expect(_sidebar, findsNothing);
    expect(find.text('Home page'), findsOneWidget);
  });

  testWidgets('[ toggles the sidebar', (tester) async {
    _setWidth(tester, 1280);
    await _pump(tester);
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.bracketLeft);
    await tester.pumpAndSettle();
    expect(tester.getSize(_sidebar).width, 76);
  });

  testWidgets('New opens a menu of things to create, plus import while it is on', (tester) async {
    _setWidth(tester, 1280);
    await _pump(tester);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('shell_new')));
    await tester.pumpAndSettle();
    for (final entry in ['New personal best', 'New workout', 'Log a finished workout', 'New program']) {
      expect(find.widgetWithText(MenuItemButton, entry), findsOneWidget);
    }
    expect(find.byKey(const Key('ai_import_entry')), findsOneWidget);

    await tester.tap(find.widgetWithText(MenuItemButton, 'New workout'));
    await tester.pumpAndSettle();
    expect(find.text('New workout page'), findsOneWidget);
  });

  testWidgets('New leaves out import while imports are switched off', (tester) async {
    _setWidth(tester, 1280);
    await _pump(tester, importEnabled: false);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('shell_new')));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(MenuItemButton, 'New program'), findsOneWidget);
    expect(find.byKey(const Key('ai_import_entry')), findsNothing);
  });

  testWidgets('the account card names the user and their plan, and opens Profile', (tester) async {
    _setWidth(tester, 1280);
    await _pump(tester);
    await tester.pumpAndSettle();

    expect(_inSidebar('Pat Lifter'), findsOneWidget);
    expect(_inSidebar('Free'), findsOneWidget);
    expect(_inSidebar('ADMIN'), findsNothing);
    expect(_inSidebar('Admin'), findsNothing);

    await tester.tap(find.byKey(const Key('sidebar_account')));
    await tester.pumpAndSettle();
    expect(find.text('Profile page'), findsOneWidget);
  });

  testWidgets('Profile opened from the sidebar keeps a way back after the window narrows', (tester) async {
    _setWidth(tester, 1280);
    await _pump(tester, initial: '/shell/training/programs');
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('sidebar_account')));
    await tester.pumpAndSettle();
    // A second click while it's showing doesn't stack another copy.
    await tester.tap(find.byKey(const Key('sidebar_account')));
    await tester.pumpAndSettle();
    expect(find.text('Profile page'), findsOneWidget);
    // Beside the sidebar there's no back arrow; the sidebar is the way back.
    expect(find.byTooltip('Back'), findsNothing);

    _setWidth(tester, 400);
    await tester.pumpAndSettle();
    expect(_sidebar, findsNothing);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Programs page'), findsOneWidget);
  });

  testWidgets('admins get the Admin row and the role pill', (tester) async {
    _setWidth(tester, 1280);
    await _pump(tester, roles: {'admin'});
    await tester.pumpAndSettle();

    expect(_inSidebar('ADMIN'), findsOneWidget);
    await tester.tap(_inSidebar('Admin'));
    await tester.pumpAndSettle();
    expect(find.text('Admin page'), findsOneWidget);
  });

  testWidgets('Imports is hidden while nothing runs or waits for review', (tester) async {
    _setWidth(tester, 1280);
    await _pump(tester);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sidebar_imports')), findsNothing);
  });

  testWidgets('Imports lists running and ready imports, and opens a review or the import screen', (tester) async {
    _setWidth(tester, 1280);
    final now = DateTime.now();
    await _pump(
      tester,
      imports: [
        ImportListItem(
          importId: 'a',
          name: 'week-1.pdf + 3 more',
          state: ImportItemState.reading,
          startedAt: now,
          job: AiImportJob(id: 'job-a', importId: 'a', status: 'processing', startedAt: now),
        ),
        ImportListItem(
          importId: 'b',
          name: 'Hypertrophy Block A',
          state: ImportItemState.ready,
          startedAt: now,
          job: AiImportJob(id: 'job-b', importId: 'b', status: 'ready', startedAt: now),
        ),
      ],
    );
    await tester.pump();

    expect(find.byKey(const Key('sidebar_imports')), findsOneWidget);
    expect(_inSidebar('IMPORTS'), findsOneWidget);
    // Ready to review comes first, with its own mark rather than the live dot.
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('sidebar_import_b'))).dy,
      lessThan(tester.getTopLeft(find.byKey(const ValueKey('sidebar_import_a'))).dy),
    );
    expect(
      find.descendant(of: find.byKey(const ValueKey('sidebar_import_b')), matching: find.byIcon(Icons.checklist)),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('sidebar_import_b')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Import review page'), findsOneWidget);

    await tester.tap(find.byKey(const Key('sidebar_imports_all')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Import page'), findsOneWidget);
  });

  testWidgets('Running is hidden when nothing is running', (tester) async {
    _setWidth(tester, 1280);
    await _pump(tester);
    await tester.pumpAndSettle();

    expect(_inSidebar('RUNNING'), findsNothing);
  });

  testWidgets('Running shows a live session and today in a program run, and opens them', (tester) async {
    _setWidth(tester, 1280);
    final now = DateTime.now();
    await _pump(
      tester,
    workouts: [
      Workout(
        id: 'w1',
        userId: 'u',
        title: 'Push day',
        date: now,
        updatedAt: now,
        workoutGroupId: 'g1',
        status: 'in_progress',
        startedAt: now.subtract(const Duration(minutes: 5)),
      ),
    ],
    instances: [
      ProgramInstance(
        id: 'i1',
        programId: 'p1',
        userId: 'u',
        programName: 'ZT 6 Week Program',
        startedAt: DateTime(now.year, now.month, now.day),
        status: 'active',
        structure: const [
          StatsWeek([StatsDay(id: 'd1', dayOffset: 0, isRest: false)]),
        ],
      ),
    ],
    );
    // The session clock ticks every second, so pump rather than settle.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(_inSidebar('Push day'), findsOneWidget);
    expect(_inSidebar('ZT 6 Week Program'), findsOneWidget);
    expect(find.textContaining('Week 1'), findsOneWidget);
    expect(_inSidebar('RUNNING'), findsOneWidget);

    await tester.tap(_inSidebar('ZT 6 Week Program'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Run page'), findsOneWidget);
  });

  testWidgets('a detail page under Training leads its title with the view, not the tab', (tester) async {
    _setWidth(tester, 1280);
    await _pump(tester, initial: '/programs/p1');
    await tester.pumpAndSettle();

    expect(_sidebar, findsOneWidget);
    expect(
      find.descendant(of: find.byKey(const Key('breadcrumb_section')), matching: find.text('Programs')),
      findsOneWidget,
    );
    expect(find.text('ZT 6 Week Program'), findsOneWidget);

    await tester.tap(find.byKey(const Key('breadcrumb_section')));
    await tester.pumpAndSettle();
    expect(find.text('Programs page'), findsOneWidget);
  });

  testWidgets('on a phone the detail title is the plain title', (tester) async {
    _setWidth(tester, 400);
    await _pump(tester, initial: '/programs/p1');
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('breadcrumb_section')), findsNothing);
    expect(find.text('Program'), findsOneWidget);
  });
}
