import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nomorex/features/profile/providers/profile_provider.dart';
import 'package:nomorex/features/community/models/community_page.dart';
import 'package:nomorex/features/workouts/models/workout.dart';
import 'package:nomorex/features/workouts/models/workout_exercise.dart';
import 'package:nomorex/features/workouts/models/workout_set.dart';
import 'package:nomorex/features/workouts/providers/finished_workouts_provider.dart';
import 'package:nomorex/features/workouts/screens/workout_history_screen.dart';

/// Serves [items] as the server would: one workout's sessions when filtered,
/// [pageSize] at a time.
class _StubHistory extends WorkoutHistoryNotifier {
  _StubHistory(this.items, {this.pageSize = 20});
  final List<Workout> items;
  final int pageSize;

  CommunityPage<Workout> _page(int count) {
    final all = [for (final w in items) if (groupId == null || w.workoutGroupId == groupId) w];
    return CommunityPage(all.take(count).toList(), hasMore: all.length > count);
  }

  @override
  Future<CommunityPage<Workout>> build(String? groupId) async => _page(pageSize);

  @override
  Future<void> loadMore() async => state = AsyncData(_page(state.value!.items.length + pageSize));
}

Workout _finished({
  required String id,
  required String groupId,
  required String title,
  required DateTime finishedAt,
  Duration duration = const Duration(hours: 1),
  String? sessionNotes,
  List<WorkoutSet> sets = const [],
}) {
  return Workout(
    id: id,
    userId: 'u1',
    title: title,
    date: finishedAt,
    updatedAt: finishedAt,
    workoutGroupId: groupId,
    status: 'finished',
    startedAt: finishedAt.subtract(duration),
    finishedAt: finishedAt,
    sessionNotes: sessionNotes,
    exercises: [
      if (sets.isNotEmpty)
        WorkoutExercise(id: 'we1', workoutId: id, exerciseId: 'e1', exerciseName: 'Bench Press', position: 0, sets: sets),
    ],
  );
}

void main() {
  testWidgets('shows an empty state when nothing has been completed yet', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workoutHistoryProvider.overrideWith2(
            (_) => _StubHistory(const []),
          ),
        ],
        child: const MaterialApp(home: WorkoutHistoryScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text("You haven't completed any workouts yet."),
      findsOneWidget,
    );
  });

  testWidgets('unfiltered: lists every completed workout, newest first', (
    tester,
  ) async {
    final workouts = [
      _finished(
        id: 'w2',
        groupId: 'g2',
        title: 'Pull Day',
        finishedAt: DateTime(2026, 8, 12),
      ),
      _finished(
        id: 'w1',
        groupId: 'g1',
        title: 'Push Day',
        finishedAt: DateTime(2026, 8, 5),
      ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workoutHistoryProvider.overrideWith2(
            (_) => _StubHistory(workouts),
          ),
        ],
        child: const MaterialApp(home: WorkoutHistoryScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Pull Day'), findsOneWidget);
    expect(find.text('Push Day'), findsOneWidget);
    expect(find.text('Filtering:'), findsNothing);
    expect(find.text('Clear filter'), findsNothing);

    // "Pull Day" (newer) should be laid out above "Push Day" (older).
    final pullTop = tester.getTopLeft(find.text('Pull Day')).dy;
    final pushTop = tester.getTopLeft(find.text('Push Day')).dy;
    expect(pullTop, lessThan(pushTop));
  });

  testWidgets(
    'filtered by groupId: shows only matching completions, with a clear filter action',
    (tester) async {
      final workouts = [
        _finished(
          id: 'w1',
          groupId: 'g1',
          title: 'Push Day',
          finishedAt: DateTime(2026, 8, 12),
        ),
        _finished(
          id: 'w1b',
          groupId: 'g1',
          title: 'Push Day',
          finishedAt: DateTime(2026, 8, 5),
        ),
        _finished(
          id: 'w2',
          groupId: 'g2',
          title: 'Pull Day',
          finishedAt: DateTime(2026, 8, 10),
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            workoutHistoryProvider.overrideWith2(
              (_) => _StubHistory(workouts),
            ),
          ],
          child: const MaterialApp(
            home: WorkoutHistoryScreen(initialGroupId: 'g1'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Push Day'), findsNWidgets(2));
      expect(find.text('Pull Day'), findsNothing);
      expect(find.textContaining('Filtering: Push Day'), findsOneWidget);

      await tester.tap(find.text('Clear filter'));
      await tester.pumpAndSettle();

      expect(find.text('Push Day'), findsNWidgets(2));
      expect(find.text('Pull Day'), findsOneWidget);
      expect(find.textContaining('Filtering:'), findsNothing);
    },
  );

  testWidgets(
    'filtered with no matching completions shows the filtered empty state',
    (tester) async {
      final workouts = [
        _finished(
          id: 'w2',
          groupId: 'g2',
          title: 'Pull Day',
          finishedAt: DateTime(2026, 8, 10),
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            workoutHistoryProvider.overrideWith2(
              (_) => _StubHistory(workouts),
            ),
          ],
          // No workout with groupId 'g1' remains finished (e.g. it was
          // discarded), so the filtered view has nothing to show even though
          // unfiltered history is non-empty.
          child: const MaterialApp(
            home: WorkoutHistoryScreen(initialGroupId: 'g1'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('No completed sessions of this workout yet.'),
        findsOneWidget,
      );
    },
  );

  WorkoutSet set(String id, int pos, {SetStatus status = SetStatus.done, int reps = 5, double? kg = 100}) => WorkoutSet(
        id: id,
        workoutExerciseId: 'we1',
        position: pos,
        weightMode: 'absolute',
        targetReps: 5,
        absoluteWeightKg: 100,
        status: status,
        actualReps: status == SetStatus.skipped ? null : reps,
        actualWeightKg: status == SetStatus.skipped ? null : kg,
      );

  Future<void> pumpHistory(WidgetTester tester, List<Workout> workouts, {String unit = 'kg'}) async {
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const WorkoutHistoryScreen()),
        GoRoute(path: '/workouts/:id/session', builder: (_, state) => Text('session:${state.pathParameters['id']}')),
      ],
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [
        workoutHistoryProvider.overrideWith2((_) => _StubHistory(workouts)),
        unitPreferenceProvider.overrideWithValue(unit),
      ],
      child: MaterialApp.router(routerConfig: router),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('older sessions load a page at a time', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        workoutHistoryProvider.overrideWith2(
          (_) => _StubHistory(pageSize: 2, [
            for (var i = 1; i <= 3; i++)
              _finished(id: 'w$i', groupId: 'g$i', title: 'Session $i', finishedAt: DateTime(2026, 8, 20 - i)),
          ]),
        ),
        unitPreferenceProvider.overrideWithValue('kg'),
      ],
      child: const MaterialApp(home: WorkoutHistoryScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Session 2'), findsOneWidget);
    expect(find.text('Session 3'), findsNothing);

    await tester.ensureVisible(find.text('Load more'));
    await tester.tap(find.text('Load more'));
    await tester.pumpAndSettle();
    expect(find.text('Session 3'), findsOneWidget);
    expect(find.text('Load more'), findsNothing);
  });

  testWidgets('each session shows its date, duration, sets done and skipped, total load and notes', (tester) async {
    await pumpHistory(tester, [
      _finished(
        id: 'w1',
        groupId: 'g1',
        title: 'Push Day',
        finishedAt: DateTime(2026, 8, 12),
        duration: const Duration(hours: 1, minutes: 15, seconds: 30),
        sessionNotes: 'Felt strong today',
        sets: [set('a', 0), set('b', 1, reps: 3, kg: 110), set('c', 2, status: SetStatus.skipped)],
      ),
    ]);

    expect(find.text('Aug 12, 2026'), findsOneWidget);
    expect(find.text('01:15:30'), findsOneWidget);
    expect(find.text('2/3 sets'), findsOneWidget);
    expect(find.text('1 skipped'), findsOneWidget);
    // 5 × 100 + 3 × 110.
    expect(find.text('830 kg'), findsOneWidget);
    expect(find.text('Felt strong today'), findsOneWidget);
  });

  testWidgets('the total follows the unit setting, both units included', (tester) async {
    await pumpHistory(
      tester,
      [_finished(id: 'w1', groupId: 'g1', title: 'Push Day', finishedAt: DateTime(2026, 8, 12), sets: [set('a', 0)])],
      unit: 'both',
    );
    expect(find.text('1,102 lbs / 500 kg'), findsOneWidget);
    expect(find.textContaining('skipped'), findsNothing, reason: 'nothing skipped, nothing said');
  });

  testWidgets('a session without notes shows no notes line', (tester) async {
    await pumpHistory(tester, [
      _finished(id: 'w1', groupId: 'g1', title: 'Push Day', finishedAt: DateTime(2026, 8, 12)),
    ]);
    expect(find.text('No notes provided'), findsNothing);
  });

  testWidgets('tapping a session opens its summary', (tester) async {
    await pumpHistory(tester, [
      _finished(id: 'w1', groupId: 'g1', title: 'Push Day', finishedAt: DateTime(2026, 8, 12)),
    ]);
    await tester.tap(find.text('Push Day'));
    await tester.pumpAndSettle();
    expect(find.text('session:w1'), findsOneWidget);
  });
}
