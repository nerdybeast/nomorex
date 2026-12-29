import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:genkit/genkit.dart';
import 'package:import_pipeline/import_pipeline.dart' show ImportRunNoWorkout, ImportRunOk, ImportRunOutcome, ImportType;
import 'package:nomorex/features/ai/core/ai_model.dart';
import 'package:nomorex/features/ai/core/ai_models_provider.dart';
import 'package:nomorex/features/ai/core/ai_provider.dart';
import 'package:nomorex/features/ai/core/ai_provider_exception.dart';
import 'package:nomorex/features/ai/core/ai_settings_provider.dart';
import 'package:nomorex/features/ai/models/ai_import_job.dart';
import 'package:nomorex/features/ai/models/ai_import_limits.dart';
import 'package:nomorex/features/ai/providers/ai_import_intake_provider.dart';
import 'package:nomorex/features/ai/providers/ai_import_jobs_provider.dart';
import 'package:nomorex/features/ai/providers/ai_import_path_provider.dart';
import 'package:nomorex/features/ai/providers/ai_import_runs_provider.dart';
import 'package:nomorex/features/ai/utils/genkit_call.dart';
import 'package:nomorex/features/ai/utils/import_file_cache.dart';
import 'package:nomorex/features/ai/utils/import_file_cache_memory.dart';
import 'package:nomorex/features/ai/utils/import_error_report.dart';
import 'package:nomorex/features/ai/utils/import_file_check.dart';
import 'package:nomorex/features/auth/providers/auth_provider.dart';
import 'package:http/http.dart' as http;
import 'package:import_pipeline/import_pipeline.dart' show ImportRunInvalidOutput;
import 'package:sentry_flutter/sentry_flutter.dart' show SentryLevel;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/ai_fakes.dart';

const _limits = AiImportLimits(maxImages: 8, maxPdfPages: 10, maxImageBytes: 7000000, maxPdfBytes: 20000000);

final _uuid = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');

ImportPage _jpeg() => ImportPage(type: ImportFileType.jpeg, bytes: Uint8List.fromList([0xFF, 0xD8, 0xFF, 1, 2]));
ImportPage _pdf(String name) => ImportPage(type: ImportFileType.pdf, bytes: Uint8List(4), name: name, pdfPages: 1);

/// How [_FakeRuns] answers. Kept off the notifier, which may expose only
/// final fields (riverpod_lint's `avoid_public_notifier_properties`).
class _Script {
  AiImportCheck check = const AiImportCheck(allowed: true);
  int? failUploadAt;
  Object uploadError = const StorageException('network down', statusCode: 'ClientException');
  Object? failRunError;
  Completer<void>? holdFirstUpload;
  Object? startError;
  ImportRunOutcome outcome = const ImportRunOk({'type': 'workout'}, ImportType.workout);
  Object? readError;
  Completer<void>? holdRead;
  Object? saveError;

  /// Runs as the job is opened, and can refuse it.
  void Function(String? model)? onBegin;
}

/// Records every network call, and fails or blocks on demand.
class _FakeRuns extends AiImportRunsNotifier {
  _FakeRuns(this.script);

  final _Script script;
  final calls = <String>[];
  final uploads = <(String, String)>[];
  final removed = <List<String>>[];
  final starts = <({String importId, String? requestedType, ImportSource? source})>[];
  final begins = <({String importId, String provider, String? requestedType, ImportSource? source})>[];
  final begunModels = <String?>[];
  final reads = <({String modelName, int pages, String? requestedType})>[];
  final saves = <({String jobId, String importId, String detectedType, String? requestedType})>[];
  final fails = <(String, String)>[];
  final cancels = <String>[];
  final reports = <({Object error, ImportErrorStage stage, String provider, String? failureCode, SentryLevel level})>[];

  @override
  String? currentUserId() => 'u1';

  @override
  Future<AiImportCheck> checkImport() async {
    calls.add('check');
    return script.check;
  }

  @override
  Future<void> uploadFile(String path, Uint8List bytes, String contentType) async {
    calls.add('upload');
    if (uploads.isEmpty && script.holdFirstUpload != null) await script.holdFirstUpload!.future;
    if (script.failUploadAt == uploads.length) throw script.uploadError;
    uploads.add((path, contentType));
  }

  @override
  Future<void> removeFiles(List<String> paths) async {
    calls.add('remove');
    removed.add(paths);
  }

  @override
  Future<String> startImport(String importId, {String? requestedType, ImportSource? source}) async {
    calls.add('start');
    starts.add((importId: importId, requestedType: requestedType, source: source));
    if (script.startError != null) throw script.startError!;
    return 'hosted-job-${starts.length}';
  }

  @override
  Future<String> beginRun({
    required String importId,
    required CloudAiProvider provider,
    String? requestedType,
    ImportSource? source,
    String? model,
  }) async {
    calls.add('begin');
    begunModels.add(model);
    if (script.onBegin case final onBegin?) onBegin(model);
    begins.add((importId: importId, provider: provider.id, requestedType: requestedType, source: source));
    return 'job-${begins.length}';
  }

  @override
  Future<ImportRunOutcome> readFiles({
    required String modelName,
    required CloudAiProvider provider,
    required List<ImportPage> pages,
    required CancellationToken cancel,
    String? requestedType,
  }) async {
    calls.add('read');
    reads.add((modelName: modelName, pages: pages.length, requestedType: requestedType));
    if (script.holdRead case final hold?) {
      await Future.any([hold.future, cancel.whenCancelled]);
      if (cancel.isCancelled) throw GenkitException('aborted', status: StatusCode.cancelled);
    }
    if (script.readError case final error?) throw error;
    return script.outcome;
  }

  @override
  Future<void> saveResult({
    required String jobId,
    required String importId,
    required String detectedType,
    required Map<String, dynamic> result,
    required CloudAiProvider provider,
    String? requestedType,
    String? model,
    int? inputTokens,
    int? outputTokens,
  }) async {
    calls.add('save');
    saves.add((jobId: jobId, importId: importId, detectedType: detectedType, requestedType: requestedType));
    if (script.saveError case final error?) throw error;
  }

  @override
  Future<void> failRun(String jobId, String failureCode) async {
    calls.add('fail');
    fails.add((jobId, failureCode));
    if (script.failRunError case final error?) throw error;
  }

  @override
  Future<void> cancelJob(String jobId) async {
    calls.add('cancel');
    cancels.add(jobId);
  }

  @override
  Future<void> keepScreenOn(bool on) async => calls.add(on ? 'awake' : 'asleep');

  @override
  Future<void> reportError(
    Object error,
    StackTrace stackTrace, {
    required ImportErrorStage stage,
    required String provider,
    String? failureCode,
    SentryLevel level = SentryLevel.error,
  }) async => reports.add((error: error, stage: stage, provider: provider, failureCode: failureCode, level: level));
}

void main() {
  late _Script script;
  late _FakeRuns runs;
  late MemoryImportFileCache cache;
  late FakeModelServer models;
  late ProviderContainer container;

  Future<void> setUpWith({Map<CloudAiProvider, String>? keys, bool hostedOn = false, bool failingStore = false}) async {
    SharedPreferences.setMockInitialValues({if (keys != null && keys.isNotEmpty) 'ai_cloud_provider': keys.keys.first.id});
    script = _Script();
    runs = _FakeRuns(script);
    cache = MemoryImportFileCache();
    models = FakeModelServer();
    container = ProviderContainer(
      overrides: [
        currentAuthUserProvider.overrideWithValue(null),
        aiImportLimitsProvider.overrideWith(
          (ref) async => AiImportLimits(
            maxImages: _limits.maxImages,
            maxPdfPages: _limits.maxPdfPages,
            maxImageBytes: _limits.maxImageBytes,
            maxPdfBytes: _limits.maxPdfBytes,
            enabled: hostedOn,
          ),
        ),
        aiImportJobsProvider.overrideWith(_NoJobs.new),
        ...aiDeviceOverrides(keys: FakeAiKeyStore(keys: keys, failing: failingStore), cache: cache, models: models),
        aiImportRunsProvider.overrideWith(() => runs),
      ],
    );
    addTearDown(container.dispose);
    container.listen(aiImportRunsProvider, (_, _) {});
    container.listen(aiImportPathProvider, (_, _) {});
    await container.read(aiSettingsProvider.future);
    await container.read(aiImportLimitsProvider.future);
  }

  Map<String, ImportRun> state() => container.read(aiImportRunsProvider);
  AiImportRunsNotifier notifier() => container.read(aiImportRunsProvider.notifier);

  group('which path an import takes', () {
    test("the lifter's own key wins over the hosted alpha", () async {
      await setUpWith(keys: {CloudAiProvider.gemini: 'AIza-test'}, hostedOn: true);
      expect(container.read(aiImportPathProvider), ImportPath.local);
      expect(container.read(aiImportAvailableProvider), isTrue);
    });

    test('with no key, the hosted alpha while it is on', () async {
      await setUpWith(hostedOn: true);
      expect(container.read(aiImportPathProvider), ImportPath.hosted);
    });

    test('with no key and the alpha off, the settings', () async {
      await setUpWith();
      expect(container.read(aiImportPathProvider), ImportPath.needsKey);
      expect(container.read(aiImportAvailableProvider), isTrue, reason: 'adding a key is a way in');
    });

    test('hidden where no key can be stored and the alpha is off', () async {
      await setUpWith(failingStore: true);
      expect(container.read(aiImportPathProvider), ImportPath.unavailable);
      expect(container.read(aiImportAvailableProvider), isFalse);
    });

    test("a local run takes its provider's file limits", () async {
      await setUpWith(keys: {CloudAiProvider.gemini: 'AIza-test'});
      final limits = await container.read(aiImportIntakeLimitsProvider.future);
      expect(limits.maxPdfBytes, 14000000, reason: "Gemini's inline request limit");
      expect(limits.maxTotalBytes, 14000000);
    });
  });

  group('the chosen model', () {
    const claude = CloudAiProvider.anthropic;
    const sonnet = AiModel(
      provider: claude,
      apiName: 'claude-sonnet-5-5',
      displayName: 'Claude Sonnet 5.5',
      isRecommended: true,
    );
    const haiku = AiModel(provider: claude, apiName: 'claude-haiku-5-5', displayName: 'Claude Haiku 5.5');

    Future<void> pickHaiku() async {
      await setUpWith(keys: {claude: 'sk-ant-test'});
      models.models = [sonnet, haiku];
      await container.read(aiModelPicksProvider.notifier).pick(claude, haiku);
    }

    test('reads the files and is named to the server', () async {
      await pickHaiku();
      await notifier().start([_jpeg()]);
      await pumpEventQueue();
      expect(runs.begunModels, ['anthropic/claude-haiku-5-5']);
      expect(runs.reads.single.modelName, 'anthropic/claude-haiku-5-5');
    });

    test('Recommended follows the list, not the built-in name', () async {
      await setUpWith(keys: {claude: 'sk-ant-test'});
      models.models = const [
        AiModel(provider: claude, apiName: 'claude-sonnet-5-6', displayName: 'Claude Sonnet 5.6', isRecommended: true),
      ];
      await notifier().start([_jpeg()]);
      await pumpEventQueue();
      expect(runs.reads.single.modelName, 'anthropic/claude-sonnet-5-6');
    });

    test('turned off since the list was read: says so, keeps the files, and Try again uses Recommended', () async {
      await pickHaiku();
      script.onBegin = (model) {
        if (model != 'anthropic/claude-haiku-5-5') return;
        models.models = [sonnet];
        throw const PostgrestException(message: "model_unavailable: x can't be used for imports", code: 'P0001');
      };
      await notifier().start([_jpeg()]);
      await pumpEventQueue();
      final run = state().values.single;
      expect(run.phase, ImportRunPhase.failed);
      expect(run.failure?.title, 'Claude Haiku 5.5 is no longer available');
      expect(run.failure?.message, contains('with Claude Sonnet 5.5'));
      expect(run.failure?.action, ImportFailureAction.tryAgain);
      expect(runs.reads, isEmpty);
      expect(runs.reports, isEmpty, reason: 'an admin turned it off; nothing is broken');

      expect(await notifier().rerunFromCache(run.importId, null), isTrue);
      await pumpEventQueue();
      expect(runs.reads.single.modelName, 'anthropic/claude-sonnet-5-5');
      expect(state(), isEmpty);
    });

    test('refused with nothing else to use points to AI assistant', () async {
      await setUpWith(keys: {claude: 'sk-ant-test'});
      script.onBegin = (_) => throw const PostgrestException(message: 'model_unavailable: x', code: 'P0001');
      await notifier().start([_jpeg()]);
      await pumpEventQueue();
      expect(state().values.single.failure?.action, ImportFailureAction.changeModel);
    });
  });

  group('a hosted import', () {
    test('checks, uploads every page in order, starts it with its files named, then leaves the list', () async {
      await setUpWith(hostedOn: true);
      expect(await notifier().start([_pdf('week 1.pdf'), _pdf('week 2.pdf')]), isNull);
      await pumpEventQueue();

      expect(runs.calls, ['check', 'upload', 'upload', 'start']);
      final start = runs.starts.single;
      expect(start.importId, matches(_uuid));
      expect(runs.uploads, [
        ('u1/${start.importId}/page-1.pdf', 'application/pdf'),
        ('u1/${start.importId}/page-2.pdf', 'application/pdf'),
      ]);
      expect(start.source?.toJson(), {
        'kind': 'pdfs',
        'count': 2,
        'names': ['week 1.pdf', 'week 2.pdf'],
      });
      expect(state(), isEmpty, reason: 'its job row lists it from here');
    });

    test('a refusal before it starts is returned, and nothing is uploaded', () async {
      await setUpWith(hostedOn: true);
      script.check = const AiImportCheck(allowed: false, reason: 'active_import');
      expect(
        await notifier().start([_jpeg()]),
        "You're running as many imports as you can at once. Wait for one to finish, then try again.",
      );
      expect(runs.calls, ['check']);
      expect(state(), isEmpty);
    });

    test('names the cap and when it resets', () async {
      await setUpWith(hostedOn: true);
      script.check = AiImportCheck(allowed: false, reason: 'daily_limit', dailyLimit: 5, resetsAt: DateTime.utc(2026, 11, 10));
      expect(await notifier().start([_jpeg()]), startsWith("You've used all 5 of today's imports. You can import again at "));
    });

    test('a failed upload deletes what was uploaded and stays listed, failed, to try again', () async {
      await setUpWith(hostedOn: true);
      script.failUploadAt = 1;
      await notifier().start([_jpeg(), _jpeg(), _jpeg()]);
      await pumpEventQueue();

      expect(runs.calls, ['check', 'upload', 'upload', 'remove']);
      expect(runs.removed.single, [runs.uploads.single.$1]);
      final run = state().values.single;
      expect(run.phase, ImportRunPhase.failed);
      expect(run.failure?.title, "The upload didn't finish");

      script.failUploadAt = null;
      expect(await notifier().tryAgain(run.importId), isNull);
      await pumpEventQueue();
      expect(runs.starts, hasLength(1));
      expect(state(), isEmpty);
    });

    test('cancelling stops after the file in flight and deletes what was uploaded', () async {
      await setUpWith(hostedOn: true);
      script.holdFirstUpload = Completer<void>();
      await notifier().start([_jpeg(), _jpeg()]);
      await pumpEventQueue();
      final run = state().values.single;
      expect(run.phase, ImportRunPhase.uploading);

      await notifier().cancel(run.importId);
      script.holdFirstUpload!.complete();
      await pumpEventQueue();

      expect(runs.calls, ['check', 'upload', 'remove']);
      expect(state(), isEmpty);
    });

    test('a refused start deletes the uploads and explains', () async {
      await setUpWith(hostedOn: true);
      script.startError = const GenkitFlowException('RESOURCE_EXHAUSTED', 'monthly_limit');
      await notifier().start([_jpeg()]);
      await pumpEventQueue();
      expect(runs.calls, ['check', 'upload', 'start', 'remove']);
      expect(state().values.single.failure?.message, "You've reached this month's import limit.");
    });

    test('a start with an unknown outcome leaves the uploads for the import to read', () async {
      await setUpWith(hostedOn: true);
      script.startError = const GenkitFlowException('NETWORK', "Couldn't reach the AI service.");
      await notifier().start([_jpeg()]);
      await pumpEventQueue();
      expect(runs.calls, ['check', 'upload', 'start']);
      expect(state().values.single.failure?.action, ImportFailureAction.none);
    });

    test('a started import is cancelled through its job', () async {
      await setUpWith(hostedOn: true);
      await notifier().cancel('import-1', jobId: 'hosted-job-9');
      expect(runs.cancels, ['hosted-job-9']);
    });

    test('trying a failed hosted job again reads its uploaded files again', () async {
      await setUpWith(hostedOn: true);
      final job = AiImportJob(
        id: 'j1',
        importId: 'import-1',
        status: 'failed',
        startedAt: DateTime(2026),
        requestedType: 'program',
      );
      expect(await notifier().tryAgain('import-1', job: job), isNull);
      expect(runs.starts.single, (importId: 'import-1', requestedType: 'program', source: null));
    });
  });

  group("an import with the lifter's key", () {
    test('opens a job, reads, saves onto it and keeps the files for a re-run', () async {
      await setUpWith(keys: {CloudAiProvider.gemini: 'AIza-test'});
      await notifier().start([_jpeg(), _jpeg()]);
      await pumpEventQueue();

      expect(runs.calls, ['awake', 'begin', 'read', 'save', 'asleep']);
      expect(runs.begins.single.provider, 'gemini');
      expect(runs.begins.single.source?.toJson(), {'kind': 'images', 'count': 2});
      expect(runs.reads.single.modelName, 'googleai/gemini-3.5-flash');
      expect(runs.saves.single.jobId, 'job-1');
      expect(state(), isEmpty);

      final cached = await cache.load(runs.saves.single.importId);
      expect(cached?.jobId, 'job-1', reason: 'kept until accepted or discarded');
    });

    test('two run side by side, and the screen stays on until both finish', () async {
      await setUpWith(keys: {CloudAiProvider.gemini: 'AIza-test'});
      script.holdRead = Completer();
      await notifier().start([_jpeg()]);
      await notifier().start([_jpeg(), _jpeg()]);
      await pumpEventQueue();

      expect(state().values.map((r) => r.phase), [ImportRunPhase.reading, ImportRunPhase.reading]);
      expect(state().values.every((r) => r.jobId != null), isTrue);
      expect(runs.calls.where((c) => c == 'asleep'), isEmpty);

      script.holdRead!.complete();
      await pumpEventQueue();
      expect(runs.saves, hasLength(2));
      expect(state(), isEmpty);
      expect(runs.calls.last, 'asleep');
    });

    test('a refused key fails the job with its code, keeps the files and points to the settings', () async {
      await setUpWith(keys: {CloudAiProvider.anthropic: 'sk-ant-test'});
      script.readError = GenkitException('invalid x-api-key', status: StatusCode.unauthenticated);
      await notifier().start([_jpeg(), _jpeg()]);
      await pumpEventQueue();

      expect(runs.fails.single, ('job-1', 'key_refused'));
      final importId = runs.begins.single.importId;
      final failure = notifier().failures[importId];
      expect(failure?.action, ImportFailureAction.checkKey);
      expect(failure?.title, "Claude didn't accept your key");
      expect(failure?.message, isNot(contains('x-api-key')), reason: "never the provider's error");
      expect(await cache.load(importId), isNotNull);
      expect(state(), isEmpty, reason: 'its job row shows the failure');
    });

    test('each kind of failure says what to do', () async {
      await setUpWith(keys: {CloudAiProvider.gemini: 'AIza-test'});
      final cases = {
        AiErrorCode.billing: ImportFailureAction.switchProvider,
        AiErrorCode.rateLimited: ImportFailureAction.tryAgain,
        AiErrorCode.network: ImportFailureAction.tryAgain,
        AiErrorCode.tooLong: ImportFailureAction.none,
        AiErrorCode.modelNotFound: ImportFailureAction.changeModel,
      };
      for (final MapEntry(key: code, value: action) in cases.entries) {
        final failure = importFailureFor(
          AiProviderException(code, provider: CloudAiProvider.gemini),
          CloudAiProvider.gemini,
        );
        expect(failure.action, action, reason: code.name);
        expect(failure.message, isNotEmpty);
      }
    });

    test('files with no training in them fail as such', () async {
      await setUpWith(keys: {CloudAiProvider.gemini: 'AIza-test'});
      script.outcome = const ImportRunNoWorkout();
      await notifier().start([_jpeg()]);
      await pumpEventQueue();
      expect(runs.fails.single.$2, 'no_workout_found');
      expect(runs.saves, isEmpty);
    });

    test('too many imports waiting for review is explained', () async {
      await setUpWith(keys: {CloudAiProvider.gemini: 'AIza-test'});
      script.saveError = const PostgrestException(message: 'too_many_pending: review or discard an import first');
      await notifier().start([_jpeg()]);
      await pumpEventQueue();
      expect(notifier().failures.values.single.message, contains('20 imports waiting'));
    });

    test('cancelling cancels the job and keeps the files to try again', () async {
      await setUpWith(keys: {CloudAiProvider.gemini: 'AIza-test'});
      script.holdRead = Completer();
      await notifier().start([_jpeg(), _jpeg()]);
      await pumpEventQueue();
      final run = state().values.single;

      await notifier().cancel(run.importId);
      await pumpEventQueue();
      expect(runs.cancels, ['job-1']);
      expect(runs.saves, isEmpty);
      expect(state(), isEmpty);
      expect(await cache.load(run.importId), isNotNull);
    });

    test("trying a stopped or cancelled job again re-reads this device's copy", () async {
      await setUpWith(keys: {CloudAiProvider.gemini: 'AIza-test'});
      const importId = '44444444-4444-4444-8444-444444444444';
      await cache.save(CachedImport(importId: importId, provider: 'gemini', pages: [_jpeg()]));
      final job = AiImportJob(id: 'j0', importId: importId, status: 'cancelled', startedAt: DateTime(2026), provider: 'gemini');

      expect(await notifier().tryAgain(importId, job: job), isNull);
      await pumpEventQueue();
      expect(runs.begins.single.importId, importId);
      expect(runs.saves.single.importId, importId);
    });

    test('re-running as the other type reads the copy as the type asked for', () async {
      await setUpWith(keys: {CloudAiProvider.gemini: 'AIza-test'});
      const importId = '55555555-5555-4555-8555-555555555555';
      await cache.save(CachedImport(importId: importId, provider: 'gemini', pages: [_jpeg()], jobId: 'job-0'));

      expect(await notifier().rerunFromCache(importId, 'program'), isTrue);
      await pumpEventQueue();
      expect(runs.reads.single.requestedType, 'program');
      expect(runs.saves.single.requestedType, 'program');
    });

    test('files with no PRs can be read again as training', () async {
      await setUpWith(keys: {CloudAiProvider.gemini: 'AIza-test'});
      const importId = '77777777-7777-4777-8777-777777777777';
      await cache.save(CachedImport(importId: importId, provider: 'gemini', pages: [_jpeg()], requestedType: 'prs'));
      final job = AiImportJob(
        id: 'j0',
        importId: importId,
        status: 'failed',
        failureCode: 'no_workout_found',
        requestedType: 'prs',
        startedAt: DateTime(2026),
        provider: 'gemini',
      );

      expect(await notifier().readAsTraining(importId, job), isNull);
      await pumpEventQueue();
      expect(runs.reads.single.requestedType, isNull);
      expect(runs.begins.single.requestedType, isNull);
    });

    test('is refused when the device no longer has the files', () async {
      await setUpWith(keys: {CloudAiProvider.gemini: 'AIza-test'});
      expect(await notifier().rerunFromCache('66666666-6666-4666-8666-666666666666', 'program'), isFalse);
      final job = AiImportJob(
        id: 'j',
        importId: '66666666-6666-4666-8666-666666666666',
        status: 'failed',
        startedAt: DateTime(2026),
        provider: 'gemini',
      );
      expect(await notifier().tryAgain(job.importId, job: job), contains('no longer has the files'));
      expect(runs.reads, isEmpty);
    });
  });

  group('reporting to Sentry', () {
    test('a model error nobody can act on is reported with its provider and code', () async {
      await setUpWith(keys: {CloudAiProvider.gemini: 'AIza-test'});
      final cause = GenkitException('weird', status: StatusCode.dataLoss);
      script.readError = cause;
      await notifier().start([_jpeg()]);
      await pumpEventQueue();

      final report = runs.reports.single;
      expect(report.stage, ImportErrorStage.localRun);
      expect(report.provider, 'gemini');
      expect(report.failureCode, 'model_error');
      expect(report.level, SentryLevel.error);
    });

    test('a refused key, a rate limit or a lost connection is not', () async {
      await setUpWith(keys: {CloudAiProvider.anthropic: 'sk-ant-test'});
      for (final error in [
        GenkitException('invalid x-api-key', status: StatusCode.unauthenticated),
        GenkitException('slow down', status: StatusCode.resourceExhausted),
        http.ClientException('offline'),
      ]) {
        script.readError = error;
        await notifier().start([_jpeg()]);
        await pumpEventQueue();
      }
      expect(runs.fails, hasLength(3));
      expect(runs.reports, isEmpty);
    });

    test('files with no training in them are not reported', () async {
      await setUpWith(keys: {CloudAiProvider.gemini: 'AIza-test'});
      script.outcome = const ImportRunNoWorkout();
      await notifier().start([_jpeg()]);
      await pumpEventQueue();
      expect(runs.reports, isEmpty);
    });

    test("an answer that can't be read is a warning, carrying none of it", () async {
      await setUpWith(keys: {CloudAiProvider.gemini: 'AIza-test'});
      script.outcome = const ImportRunInvalidOutput();
      await notifier().start([_jpeg()]);
      await pumpEventQueue();
      final report = runs.reports.single;
      expect(report.error, isA<ImportOutputUnreadable>());
      expect(report.level, SentryLevel.warning);
      expect(report.failureCode, 'invalid_output');
    });

    test('too many imports waiting is not reported; another database error is', () async {
      await setUpWith(keys: {CloudAiProvider.gemini: 'AIza-test'});
      script.saveError = const PostgrestException(message: 'too_many_pending: review or discard an import first');
      await notifier().start([_jpeg()]);
      await pumpEventQueue();
      expect(runs.reports, isEmpty);

      script.saveError = const PostgrestException(message: 'permission denied for function', code: '42501');
      await notifier().start([_jpeg()]);
      await pumpEventQueue();
      expect(runs.reports.single.error, isA<PostgrestException>());
    });

    test('a failure recording the outcome is reported, so a job left processing shows up', () async {
      await setUpWith(keys: {CloudAiProvider.gemini: 'AIza-test'});
      script.outcome = const ImportRunNoWorkout();
      script.failRunError = const PostgrestException(message: 'job not found');
      await notifier().start([_jpeg()]);
      await pumpEventQueue();
      final report = runs.reports.single;
      expect(report.stage, ImportErrorStage.recordOutcome);
      expect(report.failureCode, 'no_workout_found');
    });

    test('a hosted upload refused by the server is reported; one cut off by the connection is not', () async {
      await setUpWith(hostedOn: true);
      script.failUploadAt = 0;
      await notifier().start([_jpeg()]);
      await pumpEventQueue();
      expect(runs.reports, isEmpty);

      script.uploadError = const StorageException('new row violates row-level security policy', statusCode: '403');
      await notifier().start([_jpeg()]);
      await pumpEventQueue();
      expect(runs.reports.single.stage, ImportErrorStage.upload);
      expect(runs.reports.single.provider, 'hosted');
    });

    test("a hosted start that failed on the server's side is reported; a refusal is not", () async {
      await setUpWith(hostedOn: true);
      script.startError = const GenkitFlowException('RESOURCE_EXHAUSTED', 'monthly_limit');
      await notifier().start([_jpeg()]);
      await pumpEventQueue();
      expect(runs.reports, isEmpty);

      script.startError = const GenkitFlowException('INTERNAL', 'Something went wrong.');
      await notifier().start([_jpeg()]);
      await pumpEventQueue();
      expect(runs.reports.single.stage, ImportErrorStage.start);
    });
  });

  test('connectivity errors are told apart from server answers', () {
    expect(isConnectivityError(http.ClientException('offline')), isTrue);
    expect(isConnectivityError(TimeoutException('slow')), isTrue);
    expect(isConnectivityError(const StorageException('x', statusCode: 'ClientException')), isTrue);
    expect(isConnectivityError(const StorageException('x', statusCode: '403')), isFalse);
    expect(isConnectivityError(const StorageException('x')), isFalse);
    expect(isConnectivityError(const PostgrestException(message: 'x')), isFalse);
  });

  test('newImportId makes version 4 UUIDs', () {
    final ids = {for (var i = 0; i < 50; i++) newImportId()};
    expect(ids, hasLength(50));
    expect(ids.every(_uuid.hasMatch), isTrue);
  });
}

class _NoJobs extends AiImportJobsNotifier {
  @override
  Future<List<AiImportJob>> build() async => const [];
}
