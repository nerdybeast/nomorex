import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nomorex/core/utils/owner_name.dart';
import 'package:nomorex/features/community/models/community_page.dart';
import 'package:nomorex/features/community/models/community_tab_request.dart';
import 'package:nomorex/features/community/providers/community_programs_provider.dart';
import 'package:nomorex/features/community/providers/community_workouts_provider.dart';
import 'package:nomorex/features/community/screens/community_screen.dart';
import 'package:nomorex/features/programs/models/program.dart';
import 'package:nomorex/features/programs/models/program_day.dart';
import 'package:nomorex/features/programs/models/program_week.dart';
import 'package:nomorex/features/workouts/models/workout_exercise.dart';
import 'package:nomorex/features/workouts/models/workout.dart';

class _StubCommunityWorkoutsNotifier extends CommunityWorkoutsNotifier {
  _StubCommunityWorkoutsNotifier(this._workouts);
  final List<Workout> _workouts;
  @override
  Future<CommunityPage<Workout>> build() async => CommunityPage(_workouts, hasMore: false);
}

class _RecordingCommunityWorkoutsNotifier extends CommunityWorkoutsNotifier {
  _RecordingCommunityWorkoutsNotifier(this.onRefresh);
  final VoidCallback onRefresh;
  @override
  Future<CommunityPage<Workout>> build() async => const CommunityPage([], hasMore: false);
  @override
  Future<void> refresh() async => onRefresh();
}

class _StubCommunityProgramsNotifier extends CommunityProgramsNotifier {
  _StubCommunityProgramsNotifier(this._programs);
  final List<Program> _programs;
  @override
  Future<CommunityPage<Program>> build() async => CommunityPage(_programs, hasMore: false);
}

class _RecordingCommunityProgramsNotifier extends CommunityProgramsNotifier {
  _RecordingCommunityProgramsNotifier(this.onRefresh);
  final VoidCallback onRefresh;
  @override
  Future<CommunityPage<Program>> build() async => const CommunityPage([], hasMore: false);
  @override
  Future<void> refresh() async => onRefresh();
}

class _PagedCommunityWorkoutsNotifier extends CommunityWorkoutsNotifier {
  _PagedCommunityWorkoutsNotifier(this._first, this._next, {required this.onLoadMore});
  final List<Workout> _first;
  final List<Workout> _next;
  final VoidCallback onLoadMore;
  @override
  Future<CommunityPage<Workout>> build() async => CommunityPage(_first, hasMore: true);
  @override
  Future<void> loadMore() async {
    onLoadMore();
    state = AsyncData(CommunityPage([..._first, ..._next], hasMore: false));
  }
}

Workout _workout({
  required String id,
  required String title,
  String? owner,
}) =>
    Workout(
      id: id,
      userId: 'other-user',
      title: title,
      date: DateTime(2026, 7, 1),
      updatedAt: DateTime(2026, 7, 1),
      workoutGroupId: id,
      isPublic: true,
      ownerDisplayName: owner,
    );

Program _program({
  required String id,
  required String name,
  String? owner,
  int weeks = 1,
}) =>
    Program(
      id: id,
      userId: 'other-user',
      name: name,
      createdAt: DateTime(2026, 7, 1),
      updatedAt: DateTime(2026, 7, 1),
      isPublic: true,
      ownerDisplayName: owner,
      weeks: [
        for (var i = 0; i < weeks; i++)
          ProgramWeek(
            id: '$id-w$i',
            programId: id,
            weekNumber: i + 1,
            position: i,
          ),
      ],
    );

Future<void> _pumpCommunity(
  WidgetTester tester, {
  List<Workout> workouts = const [],
  List<Program> programs = const [],
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        communityWorkoutsProvider.overrideWith(() => _StubCommunityWorkoutsNotifier(workouts)),
        communityProgramsProvider.overrideWith(() => _StubCommunityProgramsNotifier(programs)),
      ],
      child: const MaterialApp(home: CommunityScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

WorkoutExercise _exercise(String workoutId, int position, String name) => WorkoutExercise(
      id: '$workoutId-e$position',
      workoutId: workoutId,
      exerciseId: 'ex-$name',
      exerciseName: name,
      position: position,
    );

void main() {
  testWidgets('a tab request switches tabs, even for the same tab asked twice', (tester) async {
    Future<void> pump(CommunityTabRequest? request) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            communityWorkoutsProvider.overrideWith(() => _StubCommunityWorkoutsNotifier(const [])),
            communityProgramsProvider.overrideWith(() => _StubCommunityProgramsNotifier(const [])),
          ],
          child: MaterialApp(home: CommunityScreen(tabRequest: request)),
        ),
      );
      await tester.pumpAndSettle();
    }

    int tab() => tester.widget<TabBar>(find.byType(TabBar)).controller!.index;

    await pump(CommunityTabRequest(CommunityTab.workouts));
    expect(tab(), CommunityTab.workouts.index);

    await tester.tap(find.byKey(const Key('community_tab_programs')));
    await tester.pumpAndSettle();
    expect(tab(), CommunityTab.programs.index);

    await pump(CommunityTabRequest(CommunityTab.workouts));
    expect(tab(), CommunityTab.workouts.index);
  });

  testWidgets('a workout card previews its exercises and counts them', (tester) async {
    final workout = Workout(
      id: 'w1',
      userId: 'other-user',
      title: 'Heavy Pull Day',
      date: DateTime(2026, 7, 1),
      updatedAt: DateTime(2026, 7, 1),
      workoutGroupId: 'w1',
      isPublic: true,
      ownerDisplayName: 'BeastModeB',
      exercises: [
        for (var i = 0; i < 5; i++) _exercise('w1', i, ['Deadlift', 'Row', 'Curl', 'Shrug', 'Face Pull'][i]),
      ],
    );
    await _pumpCommunity(tester, workouts: [workout]);
    await tester.tap(find.byKey(const Key('community_tab_workouts')));
    await tester.pumpAndSettle();

    expect(find.text('Deadlift · Row · Curl  +2 more'), findsOneWidget);
    expect(find.text('5 exercises'), findsOneWidget);
  });

  testWidgets('a single-exercise workout uses the singular', (tester) async {
    final workout = Workout(
      id: 'w1',
      userId: 'other-user',
      title: 'Heavy Pull Day',
      date: DateTime(2026, 7, 1),
      updatedAt: DateTime(2026, 7, 1),
      workoutGroupId: 'w1',
      isPublic: true,
      exercises: [_exercise('w1', 0, 'Deadlift')],
    );
    await _pumpCommunity(tester, workouts: [workout]);
    await tester.tap(find.byKey(const Key('community_tab_workouts')));
    await tester.pumpAndSettle();

    expect(find.text('1 exercise'), findsOneWidget);
  });

  testWidgets('a program card shows its description, weeks and days a week', (tester) async {
    ProgramDay day(String id, {bool rest = false}) => ProgramDay(
          id: id,
          programWeekId: 'p1-w0',
          dayNumber: 1,
          title: 'Day',
          position: 0,
          isRestDay: rest,
        );
    final program = Program(
      id: 'p1',
      userId: 'other-user',
      name: 'Squat Block',
      description: 'Two weeks of heavy squats.',
      createdAt: DateTime(2026, 7, 1),
      updatedAt: DateTime(2026, 7, 1),
      isPublic: true,
      ownerDisplayName: 'BeastModeB',
      weeks: [
        ProgramWeek(
          id: 'p1-w0',
          programId: 'p1',
          weekNumber: 1,
          position: 0,
          days: [day('d1'), day('d2'), day('d3', rest: true)],
        ),
      ],
    );
    await _pumpCommunity(tester, programs: [program]);

    expect(find.text('Two weeks of heavy squats.'), findsOneWidget);
    expect(find.text('1 week'), findsOneWidget);
    expect(find.text('2 days/wk'), findsOneWidget);
  });

  testWidgets('lists public workouts attributed to their owner', (tester) async {
    await _pumpCommunity(tester, workouts: [
      _workout(id: 'w1', title: '5x5 Strength', owner: 'BeastModeB'),
      _workout(id: 'w2', title: 'Push Pull Legs', owner: 'BeastModeB'),
    ]);

    await tester.tap(find.byKey(const Key('community_tab_workouts')));
    await tester.pumpAndSettle();

    expect(find.text('5x5 Strength'), findsOneWidget);
    expect(find.text('Push Pull Legs'), findsOneWidget);
    expect(find.textContaining('by BeastModeB'), findsNWidgets(2));
  });

  testWidgets('an owner with no display name falls back to the anonymous label',
      (tester) async {
    await _pumpCommunity(tester, workouts: [
      _workout(id: 'w1', title: '5x5 Strength'),
    ]);

    await tester.tap(find.byKey(const Key('community_tab_workouts')));
    await tester.pumpAndSettle();

    expect(find.textContaining('by $kAnonymousOwnerName'), findsOneWidget);
  });

  testWidgets('search filters the workout list by title', (tester) async {
    await _pumpCommunity(tester, workouts: [
      _workout(id: 'w1', title: '5x5 Strength', owner: 'Ann'),
      _workout(id: 'w2', title: 'Push Pull Legs', owner: 'Bob'),
    ]);

    await tester.tap(find.byKey(const Key('community_tab_workouts')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('community_search')), '5x5');
    await tester.pumpAndSettle();

    expect(find.text('5x5 Strength'), findsOneWidget);
    expect(find.text('Push Pull Legs'), findsNothing);
  });

  testWidgets('search also matches the author name', (tester) async {
    await _pumpCommunity(tester, workouts: [
      _workout(id: 'w1', title: '5x5 Strength', owner: 'Ann'),
      _workout(id: 'w2', title: 'Push Pull Legs', owner: 'Bob'),
    ]);

    await tester.tap(find.byKey(const Key('community_tab_workouts')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('community_search')), 'bob');
    await tester.pumpAndSettle();

    expect(find.text('Push Pull Legs'), findsOneWidget);
    expect(find.text('5x5 Strength'), findsNothing);
  });

  testWidgets('the Programs tab lists public programs with their owner', (tester) async {
    await _pumpCommunity(
      tester,
      programs: [
        _program(id: 'p1', name: 'Squat Block', owner: 'BeastModeB', weeks: 4),
      ],
    );

    // The Programs tab is shown first, so the program is already on screen.
    expect(find.text('Squat Block'), findsOneWidget);
    expect(find.textContaining('by BeastModeB'), findsOneWidget);
    expect(find.textContaining('4 weeks'), findsOneWidget);

    await tester.tap(find.byKey(const Key('community_tab_workouts')));
    await tester.pumpAndSettle();

    expect(find.text('Squat Block'), findsNothing);
  });

  testWidgets('each tab has its own empty state', (tester) async {
    await _pumpCommunity(tester);

    expect(find.text('No public programs yet.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('community_tab_workouts')));
    await tester.pumpAndSettle();

    expect(find.text('No public workouts yet.'), findsOneWidget);
  });

  testWidgets('tapping the refresh icon refreshes both lists', (tester) async {
    var workoutsRefreshed = false;
    var programsRefreshed = false;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          communityWorkoutsProvider.overrideWith(
            () => _RecordingCommunityWorkoutsNotifier(() => workoutsRefreshed = true),
          ),
          communityProgramsProvider.overrideWith(
            () => _RecordingCommunityProgramsNotifier(() => programsRefreshed = true),
          ),
        ],
        child: const MaterialApp(home: CommunityScreen()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pumpAndSettle();

    expect(workoutsRefreshed, isTrue);
    expect(programsRefreshed, isTrue);
  });

  testWidgets('Community loads more workouts on demand, and says search covers only what is loaded',
      (tester) async {
    var loads = 0;
    final paged = _PagedCommunityWorkoutsNotifier(
      [_workout(id: 'w1', title: 'Front Squat Day')],
      [_workout(id: 'w2', title: 'Old Squat Day')],
      onLoadMore: () => loads++,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          communityWorkoutsProvider.overrideWith(() => paged),
          communityProgramsProvider.overrideWith(() => _StubCommunityProgramsNotifier(const [])),
        ],
        child: const MaterialApp(home: CommunityScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('community_tab_workouts')));
    await tester.pumpAndSettle();

    expect(find.text('Old Squat Day'), findsNothing);
    await tester.enterText(find.byType(TextField).first, 'old');
    await tester.pumpAndSettle();
    expect(find.text('No workouts match your search.'), findsOneWidget);
    expect(find.text('Searching the newest 1 workouts. Load more to search older ones.'), findsOneWidget);

    await tester.tap(find.text('Load more'));
    await tester.pumpAndSettle();
    expect(loads, 1);
    expect(find.text('Old Squat Day'), findsOneWidget);
    expect(find.text('Load more'), findsNothing);
  });
}
