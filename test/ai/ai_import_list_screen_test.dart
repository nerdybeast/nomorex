import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nomorex/core/theme/app_theme.dart';
import 'package:nomorex/features/ai/core/ai_provider.dart';
import 'package:nomorex/features/ai/core/ai_task.dart';
import 'package:nomorex/features/ai/core/model_router_provider.dart';
import 'package:nomorex/features/ai/models/ai_import_limits.dart';
import 'package:nomorex/features/ai/models/ai_import_job.dart';
import 'package:nomorex/features/ai/models/import_list_item.dart';
import 'package:nomorex/features/ai/providers/ai_import_history_provider.dart';
import 'package:nomorex/features/ai/providers/ai_import_intake_provider.dart';
import 'package:nomorex/features/ai/providers/ai_import_runs_provider.dart';
import 'package:nomorex/features/ai/providers/ai_import_path_provider.dart';
import 'package:nomorex/features/ai/screens/ai_import_screen.dart';
import 'package:nomorex/features/ai/utils/import_file_check.dart';
import 'package:nomorex/features/ai/utils/import_file_picker.dart';
import 'package:nomorex/features/auth/providers/auth_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nomorex/features/ai/providers/ai_import_gate_provider.dart';

import '../support/call_counter.dart';
import 'ai_import_job_fakes.dart';
import 'core/ai_fakes.dart';

const _limits = AiImportLimits(maxImages: 8, maxPdfPages: 10, maxImageBytes: 7000000, maxPdfBytes: 14000000);
const _gemini = AiRoute(provider: 'gemini', modelName: 'googleai/gemini-3.5-flash', cloud: CloudAiProvider.gemini);

ImportPage _jpeg() => ImportPage(type: ImportFileType.jpeg, bytes: Uint8List.fromList([0xFF, 0xD8, 0xFF]));

class _NoPicker extends ImportFilePicker {
  @override
  bool get canTakePhoto => false;
}

class _StubIntake extends AiImportIntakeNotifier {
  _StubIntake(this.initial);

  final ImportIntakeState initial;
  final runs = CallCounter();

  @override
  ImportIntakeState build() => initial;

  @override
  Future<void> submit({String? requestedType}) async {
    requested.add(requestedType);
    runs();
  }

  final requested = <String?>[];
}

class _StubHistory extends AiImportHistoryNotifier {
  @override
  Future<ImportHistory> build() async => const ImportHistory(jobs: [], hasMore: false, showDiscarded: false);
}

/// Records what the rows ask of the runs.
class _StubRuns extends AiImportRunsNotifier {
  final cancelled = <String>[];
  final retried = <String>[];

  @override
  Map<String, ImportRun> build() => const {};

  @override
  Future<void> cancel(String importId, {String? jobId}) async => cancelled.add(importId);

  @override
  Future<String?> readAsTraining(String importId, AiImportJob job) async {
    asTraining.add(importId);
    return null;
  }

  final asTraining = <String>[];

  @override
  Future<String?> tryAgain(String importId, {AiImportJob? job}) async {
    retried.add(importId);
    return null;
  }
}

final _now = DateTime.now();

ImportListItem _reading(String id, {CloudAiProvider? provider}) => ImportListItem(
  importId: id,
  name: 'week-1.pdf + 3 more',
  state: ImportItemState.reading,
  startedAt: _now,
  run: ImportRun(
    importId: id,
    pages: [_jpeg()],
    phase: ImportRunPhase.reading,
    startedAt: _now,
    provider: provider,
    jobId: 'job-$id',
  ),
);

ImportListItem _uploading(String id) => ImportListItem(
  importId: id,
  name: '3 photos',
  state: ImportItemState.uploading,
  startedAt: _now,
  run: ImportRun(importId: id, pages: [_jpeg(), _jpeg(), _jpeg()], phase: ImportRunPhase.uploading, startedAt: _now, uploaded: 1),
);

ImportListItem _job(String id, String status, ImportItemState state, {String provider = 'hosted', String? code}) {
  final job = AiImportJob(
    id: 'job-$id',
    importId: id,
    status: status,
    startedAt: _now.subtract(const Duration(days: 2)),
    detectedType: 'program',
    failureCode: code,
    provider: provider,
    acceptedProgramId: status == 'accepted' ? 'p-$id' : null,
    resultTitle: 'Hypertrophy Block A',
  );
  return ImportListItem(
    importId: id,
    name: job.displayName,
    state: state,
    startedAt: job.startedAt,
    job: job,
    failureMessage: state == ImportItemState.failed ? job.failureMessage(_now, 180) : null,
  );
}

/// The import screen on [path], listing [items], under a router with the
/// settings page and a review, so links can be followed.
Future<({_StubIntake intake, _StubRuns runs})> _pump(
  WidgetTester tester, {
  required ImportPath path,
  ImportIntakeState state = const ImportIntakeState(),
  List<ImportListItem> items = const [],
  Map<String, Object> prefs = const {},
  bool forPrs = false,
  FakeModelServer? models,
}) async {
  SharedPreferences.setMockInitialValues(prefs);
  final intake = _StubIntake(state);
  final runs = _StubRuns();
  final router = GoRouter(
    initialLocation: '/home',
    routes: [
      GoRoute(
        path: '/home',
        builder: (context, _) => TextButton(onPressed: () => context.push('/ai-import'), child: const Text('open')),
      ),
      GoRoute(path: '/ai-import', builder: (_, _) => AiImportScreen(forPrs: forPrs)),
      GoRoute(path: '/profile/ai-assistant', builder: (_, _) => const Scaffold(body: Text('AI assistant settings'))),
      GoRoute(path: '/shell/training', builder: (_, _) => const Scaffold(body: Text('Training'))),
      GoRoute(path: '/ai-import/review/:jobId', builder: (_, s) => Scaffold(body: Text('Review ${s.pathParameters['jobId']}'))),
      GoRoute(path: '/programs/:id', builder: (_, s) => Scaffold(body: Text('Program ${s.pathParameters['id']}'))),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentAuthUserProvider.overrideWithValue(null),
        ...aiDeviceOverrides(models: models),
        aiImportPathProvider.overrideWithValue(path),
        modelForTaskProvider(AiTask.import).overrideWithValue(path == ImportPath.local ? _gemini : null),
        aiImportIntakeLimitsProvider.overrideWith((ref) async => _limits),
        importFilePickerProvider.overrideWithValue(_NoPicker()),
        aiImportIntakeProvider.overrideWith(() => intake),
        aiImportRunsProvider.overrideWith(() => runs),
        aiImportHistoryProvider.overrideWith(_StubHistory.new),
        importListProvider.overrideWithValue(AsyncData(items)),
        aiImportGateProvider.overrideWith(() => FakeGate(const AiImportCheck(allowed: true))),
      ],
      child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('open'));
  // Not pumpAndSettle: progress indicators never settle.
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  return (intake: intake, runs: runs);
}

void main() {
  group('no key yet', () {
    testWidgets('offers the AI assistant settings, and entering it by hand', (tester) async {
      await _pump(tester, path: ImportPath.needsKey);
      expect(find.text('Add an AI key to import'), findsOneWidget);
      expect(find.textContaining('Gemini, Claude or ChatGPT'), findsOneWidget);
      expect(find.byKey(const Key('ai_import_choose_images')), findsNothing);

      await tester.tap(find.byKey(const Key('ai_import_set_up_key')));
      await tester.pumpAndSettle();
      expect(find.text('AI assistant settings'), findsOneWidget);
    });

    testWidgets('"Enter it by hand" goes to Training', (tester) async {
      await _pump(tester, path: ImportPath.needsKey);
      await tester.tap(find.byKey(const Key('ai_import_by_hand')));
      await tester.pumpAndSettle();
      expect(find.text('Training'), findsOneWidget);
    });
  });

  group('a picked model that is gone', () {
    const prefs = {
      'ai_model_pick_u1_gemini': ['gemini-old', 'Gemini Old'],
    };
    final notice = find.byKey(const Key('ai_model_moved'));

    testWidgets('is said above the picker, until OK', (tester) async {
      await _pump(tester, path: ImportPath.local, prefs: prefs);
      expect(find.textContaining('Your imports now use Gemini 3.5 Flash.', findRichText: true), findsOneWidget);
      await tester.tap(find.byKey(const Key('ai_model_moved_ok')));
      await tester.pumpAndSettle();
      expect(notice, findsNothing);
    });

    testWidgets('Change model opens AI assistant', (tester) async {
      await _pump(tester, path: ImportPath.local, prefs: prefs);
      await tester.tap(find.byKey(const Key('ai_model_moved_change')));
      await tester.pumpAndSettle();
      expect(find.text('AI assistant settings'), findsOneWidget);
    });

    testWidgets('is not said when the list never loaded', (tester) async {
      await _pump(tester, path: ImportPath.local, prefs: prefs, models: FakeModelServer()..offline = true);
      expect(notice, findsNothing);
      expect(find.textContaining('Read with Gemini Old'), findsOneWidget);
    });
  });

  group('PRs', () {
    testWidgets('the switch changes what the files are read for', (tester) async {
      final it = await _pump(
        tester,
        path: ImportPath.hosted,
        forPrs: true,
        state: ImportIntakeState(pages: [_jpeg(), _jpeg()]),
      );
      await tester.tap(find.text('Find PRs in 2 photos'));
      await tester.pump();
      expect(it.intake.requested.last, 'prs');

      await tester.tap(find.text('Program or workout'));
      await tester.pump();
      await tester.tap(find.text('Import 2 photos'));
      await tester.pump();
      expect(it.intake.requested.last, isNull);
    });

    testWidgets('files with none offer to be read as a program or workout', (tester) async {
      final job = AiImportJob(
        id: 'j',
        importId: 'none',
        status: 'failed',
        startedAt: _now,
        requestedType: 'prs',
        failureCode: 'no_workout_found',
        source: const ImportSource(isPdf: true, count: 1, names: ['week-1.pdf']),
      );
      final it = await _pump(
        tester,
        path: ImportPath.hosted,
        items: importListItems(jobs: [job], runs: const {}, cachedIds: const {}, now: _now, maxJobSeconds: 180),
      );
      expect(find.textContaining('No PRs found'), findsOneWidget);
      await tester.ensureVisible(find.text('Details'));
      await tester.tap(find.text('Details'));
      await tester.pumpAndSettle();
      expect(find.text('Try again'), findsNothing);
      await tester.tap(find.byKey(const Key('ai_import_details_read_as_training')));
      await tester.pumpAndSettle();
      expect(it.runs.asTraining, ['none']);
    });

    test('are named by how many there are', () {
      AiImportJob job(String status, Map<String, dynamic> rest) => AiImportJob.fromJson({
        'id': 'j',
        'import_id': 'i',
        'status': status,
        'started_at': '2026-12-27T10:00:00Z',
        'requested_type': 'prs',
        'source': {'kind': 'images', 'count': 2},
        ...rest,
      });
      expect(job('ready', {'result': {'title': null, 'prCount': '9'}}).displayName, '9 PRs from 2 photos');
      expect(job('accepted', {'accepted_pr_count': 1}).displayName, '1 PR from 2 photos');
      expect(job('processing', {}).displayName, '2 photos');
    });
  });

  group('with a key', () {
    testWidgets('names the provider and counts the files on the button', (tester) async {
      await _pump(tester, path: ImportPath.local, state: ImportIntakeState(pages: [_jpeg(), _jpeg()]));
      expect(find.textContaining('Read with Gemini 3.5 Flash · your key'), findsOneWidget);
      expect(find.text('Import 2 photos'), findsOneWidget);
      expect(find.byKey(const Key('ai_import_use_own_key')), findsNothing, reason: 'already using one');
    });

    testWidgets('the first import shows the notice; declining reads nothing', (tester) async {
      final (:intake, runs: _) = await _pump(tester, path: ImportPath.local, state: ImportIntakeState(pages: [_jpeg()]));
      await tester.tap(find.byKey(const Key('ai_import_upload')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ai_import_local_notice')), findsOneWidget);
      expect(find.text('Before your first import with Gemini'), findsOneWidget);
      expect(find.textContaining("straight from this device to Google's Gemini"), findsOneWidget);
      expect(find.textContaining("Gemini's free tier"), findsOneWidget);

      await tester.tap(find.byKey(const Key('ai_import_local_notice_decline')));
      await tester.pumpAndSettle();
      expect(intake.runs.count, 0);
      expect((await SharedPreferences.getInstance()).getBool('ai_import_notice_gemini'), isNull);
    });

    testWidgets('continuing records the notice and reads the files', (tester) async {
      final (:intake, runs: _) = await _pump(tester, path: ImportPath.local, state: ImportIntakeState(pages: [_jpeg()]));
      await tester.tap(find.byKey(const Key('ai_import_upload')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ai_import_local_notice_accept')));
      await tester.pumpAndSettle();

      expect(intake.runs.count, 1);
      expect((await SharedPreferences.getInstance()).getBool('ai_import_notice_gemini'), isTrue);
    });

    testWidgets('once accepted on this device, the notice is not shown again', (tester) async {
      final (:intake, runs: _) = await _pump(
        tester,
        path: ImportPath.local,
        state: ImportIntakeState(pages: [_jpeg()]),
        prefs: {'ai_import_notice_gemini': true},
      );
      await tester.tap(find.byKey(const Key('ai_import_upload')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ai_import_local_notice')), findsNothing);
      expect(intake.runs.count, 1);
    });

  });

  group('your imports', () {
    testWidgets('a first visit explains what can be imported, with nothing listed yet', (tester) async {
      await _pump(tester, path: ImportPath.local);
      expect(find.text('Import a workout or program'), findsOneWidget);
      expect(find.textContaining('NoMoreX turns it into something you can edit and log'), findsOneWidget);
      expect(find.text('Pick the files.'), findsNothing, reason: 'a rich text run, matched below');
      expect(find.textContaining("It's read in a minute or two."), findsOneWidget);
      expect(find.textContaining('Nothing imported yet.'), findsOneWidget);
    });

    testWidgets('two imports run side by side, each with its own Cancel', (tester) async {
      final (intake: _, :runs) = await _pump(
        tester,
        path: ImportPath.local,
        items: [_reading('a', provider: CloudAiProvider.anthropic), _uploading('b')],
      );
      expect(find.text('Reading with Claude · usually 1–2 min'), findsOneWidget, reason: 'an expectation, not a stopwatch');
      expect(find.text('Uploading 2 of 3'), findsOneWidget);
      expect(find.textContaining('Nothing imported yet.'), findsNothing);
      expect(find.textContaining("It's read in a minute or two."), findsNothing);

      await tester.tap(find.byKey(const Key('ai_import_row_action_b')));
      await tester.pump();
      expect(runs.cancelled, ['b']);
    });

    testWidgets('a ready import opens its review; a saved one opens what it became', (tester) async {
      await _pump(
        tester,
        path: ImportPath.local,
        items: [_job('r', 'ready', ImportItemState.ready), _job('s', 'accepted', ImportItemState.saved)],
      );
      expect(find.text('Ready to review'), findsOneWidget);
      expect(find.text('Saved as a program'), findsOneWidget);

      await tester.tap(find.byKey(const Key('ai_import_row_action_r')));
      await tester.pumpAndSettle();
      expect(find.text('Review job-r'), findsOneWidget);
      Navigator.of(tester.element(find.text('Review job-r'))).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('ai_import_row_action_s')));
      await tester.pumpAndSettle();
      expect(find.text('Program p-s'), findsOneWidget);
    });

    testWidgets('a failed import says why and can be tried again', (tester) async {
      final (intake: _, :runs) = await _pump(
        tester,
        path: ImportPath.hosted,
        items: [_job('f', 'failed', ImportItemState.failed, code: 'no_workout_found')],
      );
      expect(find.textContaining("We couldn't find a workout or program in those files."), findsOneWidget);
      await tester.tap(find.byKey(const Key('ai_import_row_action_f')));
      await tester.pump();
      expect(runs.retried, ['f']);
    });

    testWidgets("a refused key's details point to the settings", (tester) async {
      await _pump(
        tester,
        path: ImportPath.local,
        items: [_job('k', 'failed', ImportItemState.failed, provider: 'gemini', code: 'key_refused')],
      );
      await tester.tap(find.text('Hypertrophy Block A'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ai_import_details')), findsOneWidget);
      await tester.tap(find.byKey(const Key('ai_import_details_check_key')));
      await tester.pumpAndSettle();
      expect(find.text('AI assistant settings'), findsOneWidget);
    });

    testWidgets('filters appear once the list is long, and failures leave out cancels', (tester) async {
      final few = [_reading('a'), _job('r', 'ready', ImportItemState.ready), _job('c', 'cancelled', ImportItemState.cancelled)];
      await _pump(tester, path: ImportPath.local, items: few);
      expect(find.byKey(const Key('ai_import_filter_all')), findsNothing, reason: 'three imports need no filters');

      await _pump(
        tester,
        path: ImportPath.local,
        items: [
          ...few,
          _job('f', 'failed', ImportItemState.failed, code: 'model_error'),
          for (var i = 0; i < 5; i++) _job('s$i', 'accepted', ImportItemState.saved),
        ],
      );
      await tester.tap(find.byKey(const Key('ai_import_filter_failed')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ai_import_row_f')), findsOneWidget);
      expect(find.text('Cancelled'), findsNothing);
      expect(find.text('Ready to review'), findsNothing);
    });

    testWidgets('fits a phone without overflowing', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _pump(
        tester,
        path: ImportPath.local,
        items: [_reading('a', provider: CloudAiProvider.openai), _job('r', 'ready', ImportItemState.ready)],
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a desktop window shows a table; who read an import is in its details', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _pump(
        tester,
        path: ImportPath.hosted,
        items: [_reading('a', provider: CloudAiProvider.anthropic), _job('r', 'ready', ImportItemState.ready)],
      );
      expect(find.byKey(const Key('ai_import_table')), findsOneWidget);
      expect(find.text('READ BY'), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.tap(find.textContaining('week-1.pdf + 3 more'));
      // A spinner is on screen, so pump rather than settle.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.textContaining('read by Claude, your key'), findsOneWidget);
      expect(find.byKey(const Key('ai_import_details_cancel')), findsOneWidget);
    });
  });

  testWidgets('the hosted alpha offers a way to use your own key instead', (tester) async {
    await _pump(tester, path: ImportPath.hosted);
    expect(find.textContaining('Read by NoMoreX AI'), findsOneWidget);
    await tester.tap(find.byKey(const Key('ai_import_use_own_key')));
    await tester.pumpAndSettle();
    expect(find.text('AI assistant settings'), findsOneWidget);
  });
}
