import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:genkit/genkit.dart';
import 'package:import_pipeline/import_pipeline.dart'
    show CatalogExercise, ImportFile, ImportFileProblem, ImportFileRejected, ImportRunCutOff, ImportRunInvalidOutput,
        ImportRunNoWorkout, ImportRunOk, ImportRunOutcome, ImportType, runImport;
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:sentry_flutter/sentry_flutter.dart' show SentryLevel;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../analytics/analytics.dart';
import '../../analytics/providers/analytics_provider.dart';
import '../../auth/providers/auth_provider.dart';
import '../../exercises/providers/exercises_provider.dart';
import '../core/ai_provider.dart';
import '../core/ai_models_provider.dart';
import '../core/ai_provider_exception.dart';
import '../core/ai_settings_provider.dart';
import '../core/ai_task.dart';
import '../core/genkit_provider.dart';
import '../core/model_router_provider.dart';
import '../models/ai_import_job.dart';
import '../models/ai_import_limits.dart';
import '../models/import_page.dart';
import '../utils/genkit_call.dart';
import '../utils/import_file_cache.dart';
import '../utils/import_error_report.dart';
import '../utils/import_file_check.dart';
import '../utils/import_messages.dart';
import 'ai_import_intake_provider.dart' show callStartAiImport, kAiImportBucket, newImportId;
import 'ai_import_jobs_provider.dart';

part 'ai_import_runs_provider.g.dart';

/// Where a run on this device is. Once a run has a job row its outcome lives
/// there, and the run leaves this list.
enum ImportRunPhase {
  /// Hosted: uploading the files.
  uploading,

  /// Hosted: asking the `ai` function to start.
  starting,

  /// With the lifter's own key: the model is reading.
  reading,

  /// With the lifter's own key: storing the result.
  saving,

  /// Stopped before a job row could record it (an upload or start that
  /// failed, or a run that couldn't be opened). [ImportRun.failure] says why.
  failed,
}

/// What the lifter can do about a failed run, besides discarding it.
enum ImportFailureAction {
  /// Read the same files again.
  tryAgain,

  /// The key was refused: open the AI assistant settings.
  checkKey,

  /// Out of credit or quota: try later, or choose another provider.
  switchProvider,

  /// The chosen model can't be used: pick another in AI assistant.
  changeModel,

  /// Nothing to do but discard (no workout found in the files).
  none,
}

/// Why a run stopped, worded for the lifter. Never the provider's own error.
class ImportFailure {
  const ImportFailure(this.title, this.message, {this.action = ImportFailureAction.tryAgain});

  final String title;
  final String message;
  final ImportFailureAction action;
}

/// One import being uploaded or read on this device.
class ImportRun {
  const ImportRun({
    required this.importId,
    required this.pages,
    required this.phase,
    required this.startedAt,
    this.provider,
    this.requestedType,
    this.uploaded = 0,
    this.jobId,
    this.failure,
  });

  final String importId;
  final List<ImportPage> pages;
  final ImportRunPhase phase;
  final DateTime startedAt;

  /// The provider reading it with the lifter's key; null on the hosted path.
  final CloudAiProvider? provider;

  /// `prs`, or `workout` or `program` when the lifter asked for one (a re-run).
  final String? requestedType;

  /// Files uploaded so far.
  final int uploaded;

  /// The job, once the run has one.
  final String? jobId;

  /// Why it stopped, in [ImportRunPhase.failed].
  final ImportFailure? failure;

  bool get isLocal => provider != null;
  bool get isPdf => pages.isNotEmpty && pages.every((p) => p.type == ImportFileType.pdf);

  ImportSource get source => importSourceOf(pages);

  ImportRun copyWith({ImportRunPhase? phase, int? uploaded, String? jobId, ImportFailure? failure}) => ImportRun(
    importId: importId,
    pages: pages,
    phase: phase ?? this.phase,
    startedAt: startedAt,
    provider: provider,
    requestedType: requestedType,
    uploaded: uploaded ?? this.uploaded,
    jobId: jobId ?? this.jobId,
    failure: failure,
  );
}

/// What [pages] are, for the job's `source`: never their contents.
ImportSource importSourceOf(List<ImportPage> pages) {
  final isPdf = pages.isNotEmpty && pages.every((p) => p.type == ImportFileType.pdf);
  return ImportSource(
    isPdf: isPdf,
    count: pages.length,
    names: isPdf ? [for (final p in pages) ?p.name] : const [],
  );
}

/// Asks `rerunFromCache` to leave the type to the model, rather than reuse
/// the one the files were last read as.
const kImportAnyTraining = 'auto';

/// The imports being uploaded or read on this device, by import id, newest
/// last. Several run side by side; each finishes even if the screen that
/// started it closes. A run leaves once its job row records the outcome
/// (`aiImportJobsProvider` then lists it); one that stopped before it had a
/// row stays here, failed, until it's tried again or dismissed.
@Riverpod(keepAlive: true)
class AiImportRunsNotifier extends _$AiImportRunsNotifier {
  final _cancelled = <String>{};
  final _controllers = <String, CancellationController>{};

  /// Why each own-key run failed, by import id, for the details sheet. The
  /// job row keeps only a code; this keeps the full wording while the app runs.
  final failures = <String, ImportFailure>{};

  @override
  Map<String, ImportRun> build() {
    ref.watch(currentAuthUserProvider);
    return const {};
  }

  void _put(ImportRun run) => state = {...state, run.importId: run};

  void _remove(String importId) {
    if (!state.containsKey(importId)) return;
    state = {...state}..remove(importId);
  }

  ImportRun? _run(String importId) => state[importId];

  // ---------------------------------------------------------------------------
  // Starting
  // ---------------------------------------------------------------------------

  /// Starts an import of [pages] on whichever path is open: in the app with
  /// the lifter's key when one is set, else the hosted alpha. Returns why it
  /// couldn't start (the files stay with the caller then), or null once the
  /// run is under way.
  Future<String?> start(List<ImportPage> pages, {String? requestedType}) async {
    if (pages.isEmpty) return null;
    if (currentUserId() == null) return 'Sign in to import files.';
    final route = await importRoute();
    final cloud = route?.cloud;
    if (route != null && cloud != null) {
      final run = ImportRun(
        importId: newImportId(),
        pages: pages,
        phase: ImportRunPhase.reading,
        startedAt: DateTime.now(),
        provider: cloud,
        requestedType: requestedType,
      );
      _put(run);
      unawaited(_runLocally(run, rerun: false));
      return null;
    }

    final AiImportCheck check;
    try {
      check = await checkImport();
    } catch (e, st) {
      debugPrint('[ai_import] check failed: $e');
      if (!isConnectivityError(e)) _report(e, st, stage: ImportErrorStage.check, provider: 'hosted');
      return "Couldn't check whether you can import right now. Check your connection and try again.";
    }
    if (!check.allowed) return importCheckMessage(check);
    final run = ImportRun(
      importId: newImportId(),
      pages: pages,
      phase: ImportRunPhase.uploading,
      startedAt: DateTime.now(),
      requestedType: requestedType,
    );
    _put(run);
    unawaited(_runHosted(run));
    return null;
  }

  /// Uploads every file, then starts the import. Any failure before the
  /// start deletes what was uploaded.
  Future<void> _runHosted(ImportRun run) async {
    final userId = currentUserId();
    if (userId == null) return _remove(run.importId);
    final uploaded = <String>[];
    for (var i = 0; i < run.pages.length; i++) {
      final page = run.pages[i];
      // Numbered names: the server reads files in natural order, so this is
      // the page order.
      final path = '$userId/${run.importId}/page-${i + 1}.${page.type.extension}';
      try {
        await uploadFile(path, page.bytes, page.type.contentType);
      } catch (e, st) {
        debugPrint('[ai_import] upload failed: $e');
        if (!isConnectivityError(e)) _report(e, st, stage: ImportErrorStage.upload, provider: 'hosted');
        await _removeQuietly(uploaded);
        return _failBeforeJob(
          run,
          const ImportFailure("The upload didn't finish", 'Check your connection and try again.'),
        );
      }
      uploaded.add(path);
      if (_cancelled.remove(run.importId)) {
        await _removeQuietly(uploaded);
        return _remove(run.importId);
      }
      _put((_run(run.importId) ?? run).copyWith(uploaded: uploaded.length));
    }

    _put((_run(run.importId) ?? run).copyWith(phase: ImportRunPhase.starting, uploaded: uploaded.length));
    try {
      final jobId = await startImport(run.importId, requestedType: run.requestedType, source: run.source);
      // Cancelled while it was starting: stop the job it got.
      if (_cancelled.remove(run.importId)) await _quietly(() => cancelJob(jobId), provider: 'hosted');
      ref.read(analyticsProvider).logEvent(AnalyticsEvents.aiImportStarted, {
        'requested_type': run.requestedType ?? 'auto',
        'rerun': 0,
        'provider': 'hosted',
      });
      // The job row lists it from here.
      _remove(run.importId);
      ref.invalidate(aiImportJobsProvider);
    } on GenkitFlowException catch (e, st) {
      // The function failed on its own side: a bug, not a refusal or the
      // connection. Its own log has the detail.
      if (e.status == 'INTERNAL') _report(e, st, stage: ImportErrorStage.start, provider: 'hosted');
      // NETWORK and UNKNOWN mean the outcome is unknown: the import may be
      // running and reading these files, so they're left for the cleanup
      // sweep, and the list is re-read in case it did start.
      final outcomeKnown = e.status != 'NETWORK' && e.status != 'UNKNOWN';
      if (outcomeKnown) await _removeQuietly(uploaded);
      final refused = const {'FAILED_PRECONDITION', 'RESOURCE_EXHAUSTED', 'INVALID_ARGUMENT'}.contains(e.status);
      _failBeforeJob(
        run,
        ImportFailure(
          "The import didn't start",
          refused ? importRefusalMessage(e.message) : e.message,
          action: outcomeKnown ? ImportFailureAction.tryAgain : ImportFailureAction.none,
        ),
      );
      if (!outcomeKnown) ref.invalidate(aiImportJobsProvider);
    } catch (e, st) {
      debugPrint('[ai_import] start failed: $e');
      if (!isConnectivityError(e)) _report(e, st, stage: ImportErrorStage.start, provider: 'hosted');
      await _removeQuietly(uploaded);
      _failBeforeJob(run, const ImportFailure("The import didn't start", 'Try again in a moment.'));
    }
  }

  void _failBeforeJob(ImportRun run, ImportFailure failure) {
    _cancelled.remove(run.importId);
    _put((_run(run.importId) ?? run).copyWith(phase: ImportRunPhase.failed, failure: failure));
  }

  Future<void> _removeQuietly(List<String> paths) async {
    if (paths.isEmpty) return;
    try {
      await removeFiles(paths);
    } catch (e) {
      // The cleanup sweep (#87) removes anything left behind.
      debugPrint('[ai_import] removing uploaded files failed: $e');
    }
  }

  /// Reads [run]'s files with the lifter's own provider. The files are kept
  /// on this device first, so a run that fails, is cancelled or is cut short
  /// by the app closing can be tried again, and a saved one re-run as the
  /// other type. The job row is opened before the model call
  /// (`ai_import_begin`) and closed with the result (`ai_import_save_result`)
  /// or the reason (`ai_import_fail`).
  Future<void> _runLocally(ImportRun run, {required bool rerun}) async {
    final route = await importRoute();
    final cloud = route?.cloud;
    if (route == null || cloud == null) {
      return _failBeforeJob(
        run,
        const ImportFailure('Add an AI key to import', 'Set one up in AI assistant settings, then try again.'),
      );
    }
    final controller = _controllers[run.importId] = CancellationController();
    failures.remove(run.importId);
    await _syncWakelock();
    String? jobId;
    try {
      await _cacheQuietly(
        CachedImport(importId: run.importId, provider: cloud.id, pages: run.pages, requestedType: run.requestedType),
      );
      jobId = await beginRun(
        importId: run.importId,
        provider: cloud,
        requestedType: run.requestedType,
        source: run.source,
        model: route.modelName,
      );
      _put((_run(run.importId) ?? run).copyWith(jobId: jobId));
      ref.invalidate(aiImportJobsProvider);
      ref.read(analyticsProvider).logEvent(AnalyticsEvents.aiImportStarted, {
        'requested_type': run.requestedType ?? 'auto',
        'rerun': rerun ? 1 : 0,
        'provider': cloud.id,
      });
      final outcome = await readFiles(
        modelName: route.modelName,
        provider: cloud,
        pages: run.pages,
        requestedType: run.requestedType,
        cancel: controller.token,
      );
      if (controller.isCancelled) throw AiProviderException(AiErrorCode.cancelled, provider: cloud);
      switch (outcome) {
        case ImportRunOk(:final result, :final detectedType, :final usage):
          _put((_run(run.importId) ?? run).copyWith(phase: ImportRunPhase.saving));
          await saveResult(
            jobId: jobId,
            importId: run.importId,
            detectedType: detectedType.name,
            result: result,
            provider: cloud,
            requestedType: run.requestedType,
            model: route.modelName,
            inputTokens: usage?.inputTokens,
            outputTokens: usage?.outputTokens,
          );
          await _cacheQuietly(
            CachedImport(
              importId: run.importId,
              provider: cloud.id,
              pages: run.pages,
              requestedType: run.requestedType,
              jobId: jobId,
            ),
          );
        case ImportRunNoWorkout():
          await _fail(
            jobId,
            run,
            'no_workout_found',
            run.requestedType == 'prs'
                ? const ImportFailure('No PRs found', kNoPrsFoundMessage, action: ImportFailureAction.none)
                : ImportFailure(
                    "We couldn't find a workout or program",
                    '${cloud.label} read the files but found no training in them. Check they are the right files.',
                    action: ImportFailureAction.none,
                  ),
          );
        case ImportRunInvalidOutput():
          _report(
            const ImportOutputUnreadable(),
            StackTrace.current,
            stage: ImportErrorStage.localRun,
            provider: cloud.id,
            failureCode: 'invalid_output',
            level: SentryLevel.warning,
          );
          await _fail(
            jobId,
            run,
            'invalid_output',
            ImportFailure("The import didn't finish", "${cloud.label}'s answer couldn't be read. Trying again usually works."),
          );
        case ImportRunCutOff():
          await _fail(
            jobId,
            run,
            'timeout',
            ImportFailure(
              'Too much to import in one go',
              run.requestedType == 'prs'
                  ? 'There were more PRs in these files than ${cloud.label} can read at once. '
                        'Import a few pages at a time.'
                  : 'There was more in these files than ${cloud.label} can read, even a few weeks at a time. '
                        'Split the file and import each part on its own.',
              action: ImportFailureAction.none,
            ),
          );
      }
    } on ImportFileRejected catch (e) {
      await _fail(
        jobId,
        run,
        'internal_error',
        ImportFailure("These files can't be read", _rejectionMessage(e, cloud), action: ImportFailureAction.none),
      );
    } on PostgrestException catch (e, st) {
      debugPrint('[ai_import] recording the run failed: ${e.code} ${e.message}');
      if (e.message.startsWith('model_unavailable')) {
        return await _fail(jobId, run, 'model_error', await _modelUnavailable(cloud, route));
      }
      final tooMany = e.message.startsWith('too_many_pending');
      if (!tooMany) {
        _report(e, st, stage: ImportErrorStage.localRun, provider: cloud.id, failureCode: 'internal_error');
      }
      final failure = tooMany
          ? const ImportFailure(
              'Too many imports waiting',
              'You have 20 imports waiting for review. Review or discard one, then try again.',
            )
          : const ImportFailure("The import couldn't be saved", 'Check your connection and try again.');
      await _fail(jobId, run, 'internal_error', failure);
    } catch (e, st) {
      final error = controller.isCancelled
          ? AiProviderException(AiErrorCode.cancelled, provider: cloud)
          : aiExceptionFrom(e, provider: cloud);
      if (error.code == AiErrorCode.cancelled) {
        // The files stay on this device, so the cancelled run can be tried again.
        if (jobId != null) await _quietly(() => cancelJob(jobId!), provider: cloud.id);
      } else {
        debugPrint('[ai_import] local run failed: $error');
        final code = _failureCode(error);
        if (shouldReportModelError(error)) {
          _report(error, st, stage: ImportErrorStage.localRun, provider: cloud.id, failureCode: code);
        }
        await _fail(jobId, run, code, importFailureFor(error, cloud));
      }
    } finally {
      _controllers.remove(run.importId);
      _cancelled.remove(run.importId);
      if (jobId != null || _run(run.importId)?.phase != ImportRunPhase.failed) _remove(run.importId);
      ref.invalidate(aiImportJobsProvider);
      ref.invalidate(cachedImportIdsProvider);
      await _syncWakelock();
    }
  }

  /// The server refused [route]'s model, so it was turned off since the list
  /// was read. Re-reads the list, and says what trying again would use.
  Future<ImportFailure> _modelUnavailable(CloudAiProvider cloud, AiRoute route) async {
    final choice = aiModelChoiceProvider(cloud);
    final refused = (await ref.read(choice.future)).current;
    ref.invalidate(aiModelsProvider);
    final next = (await ref.read(choice.future)).current;
    final title = '${refused.displayName} is no longer available';
    return cloudModelRoute(cloud, next.apiName) == route
        ? ImportFailure(
            title,
            'Choose another model in AI assistant, then try again. Your files are still on this device.',
            action: ImportFailureAction.changeModel,
          )
        : ImportFailure(
            title,
            'Try again to read these files with ${next.displayName}, or choose another model in AI assistant. '
            'Prices differ between models.',
          );
  }

  /// Records a failed own-key run: on its job when it has one, else on the run.
  Future<void> _fail(String? jobId, ImportRun run, String code, ImportFailure failure) async {
    failures[run.importId] = failure;
    if (jobId == null) return _failBeforeJob(run, failure);
    await _quietly(() => failRun(jobId, code), provider: run.provider?.id ?? 'hosted', failureCode: code);
  }

  Future<void> _quietly(Future<void> Function() call, {required String provider, String? failureCode}) async {
    try {
      await call();
    } catch (e, st) {
      // Left processing; the import list shows it as stopped, with Try again.
      debugPrint('[ai_import] recording the outcome failed: $e');
      if (!isConnectivityError(e)) {
        _report(e, st, stage: ImportErrorStage.recordOutcome, provider: provider, failureCode: failureCode);
      }
    }
  }

  /// Reports an unexpected failure without holding up the run.
  void _report(
    Object error,
    StackTrace stackTrace, {
    required ImportErrorStage stage,
    required String provider,
    String? failureCode,
    SentryLevel level = SentryLevel.error,
  }) {
    unawaited(
      reportError(error, stackTrace, stage: stage, provider: provider, failureCode: failureCode, level: level).catchError(
        (Object e) => debugPrint('[ai_import] reporting failed: $e'),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Cancel, retry, dismiss
  // ---------------------------------------------------------------------------

  /// Stops an import. A run on this device stops here (an upload after the
  /// file in flight, which Storage can't abort; a model call at once). A
  /// hosted import already started is marked cancelled; its worker can't be
  /// interrupted, so its answer is simply ignored.
  Future<void> cancel(String importId, {String? jobId}) async {
    final run = _run(importId);
    if (run != null && run.phase != ImportRunPhase.failed) {
      _cancelled.add(importId);
      _controllers[importId]?.cancel('cancelled by the lifter');
      return;
    }
    if (jobId == null) return;
    await cancelJob(jobId);
    ref.invalidate(aiImportJobsProvider);
  }

  /// Runs an import again. A run that never got a job starts over with the
  /// same files. A job with the lifter's own key re-reads this device's copy;
  /// a hosted one reads its uploaded files again. Returns why it couldn't,
  /// or null.
  Future<String?> tryAgain(String importId, {AiImportJob? job}) async {
    final run = _run(importId);
    if (run != null) {
      if (run.phase != ImportRunPhase.failed) return null;
      _remove(importId);
      final error = await start(run.pages, requestedType: run.requestedType);
      if (error != null) _put(run);
      return error;
    }
    if (job == null) return null;
    return _rerun(importId, job, job.requestedType);
  }

  /// Reads the files of a PR import that found none again, leaving it to the
  /// model whether they're a program or a workout. Returns why it couldn't, or
  /// null.
  Future<String?> readAsTraining(String importId, AiImportJob job) => _rerun(importId, job, null);

  Future<String?> _rerun(String importId, AiImportJob job, String? requestedType) async {
    if (job.provider != 'hosted') {
      final started = await rerunFromCache(importId, requestedType ?? kImportAnyTraining);
      return started ? null : "This device no longer has the files, so it can't read them again.";
    }
    try {
      await startImport(importId, requestedType: requestedType);
      ref.read(analyticsProvider).logEvent(AnalyticsEvents.aiImportStarted, {
        'requested_type': requestedType ?? 'auto',
        'rerun': 1,
        'provider': 'hosted',
      });
      return null;
    } on GenkitFlowException catch (e, st) {
      if (e.status == 'INTERNAL') _report(e, st, stage: ImportErrorStage.start, provider: 'hosted');
      final refused = const {'FAILED_PRECONDITION', 'RESOURCE_EXHAUSTED', 'INVALID_ARGUMENT'}.contains(e.status);
      return refused ? importRefusalMessage(e.message) : e.message;
    } catch (e, st) {
      debugPrint('[ai_import] retry failed: $e');
      if (!isConnectivityError(e)) _report(e, st, stage: ImportErrorStage.start, provider: 'hosted');
      return "The import couldn't start. Try again in a moment.";
    } finally {
      ref.invalidate(aiImportJobsProvider);
    }
  }

  /// Reads a cached import's files again, as [requestedType] if given (the
  /// type they were last read as otherwise; [kImportAnyTraining] lets the
  /// model decide), with the provider chosen now. Returns false, changing nothing, when this
  /// device no longer has them. The new run replaces the import's current one.
  Future<bool> rerunFromCache(String importId, String? requestedType) async {
    if (state[importId] case final run? when run.phase != ImportRunPhase.failed) return true;
    final CachedImport? cached;
    try {
      cached = await ref.read(importFileCacheProvider).load(importId);
    } catch (_) {
      return false;
    }
    final cloud = (await importRoute())?.cloud;
    if (cached == null || cloud == null) return false;
    final run = ImportRun(
      importId: importId,
      pages: cached.pages,
      phase: ImportRunPhase.reading,
      startedAt: DateTime.now(),
      provider: cloud,
      requestedType: requestedType == kImportAnyTraining ? null : requestedType ?? cached.requestedType,
    );
    _put(run);
    unawaited(_runLocally(run, rerun: true));
    return true;
  }

  /// Forgets a run that stopped before it had a job.
  void dismiss(String importId) {
    if (_run(importId)?.phase == ImportRunPhase.failed) _remove(importId);
  }

  Future<void> _cacheQuietly(CachedImport import) async {
    try {
      await ref.read(importFileCacheProvider).save(import);
    } catch (e, st) {
      // The run goes ahead; only a retry after the app closes is lost.
      debugPrint('[ai_import] caching the files failed: $e');
      _report(e, st, stage: ImportErrorStage.cacheFiles, provider: import.provider, level: SentryLevel.warning);
    }
  }

  /// Keeps the screen on while any run reads in the app: a phone that locks
  /// mid-run suspends the app, and the request with it.
  Future<void> _syncWakelock() async {
    final on = _controllers.isNotEmpty;
    try {
      await keepScreenOn(on);
    } catch (e) {
      debugPrint('[ai_import] wakelock: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // Network calls, split out so tests can override them
  // ---------------------------------------------------------------------------

  String? currentUserId() => ref.read(currentAuthUserProvider)?.id;

  /// The model that reads imports with the lifter's key, or null for the
  /// hosted path. Waits for the settings, since nothing may be watching the
  /// router when a run starts from elsewhere (a retry in the sidebar).
  Future<AiRoute?> importRoute() async {
    // modelForTaskProvider's rule, read once: the route is fixed for the run
    // it starts.
    final settings = await ref.read(aiSettingsProvider.future);
    final cloud = settings.activeCloud;
    return routeTask(
      AiTask.import,
      cloud: cloud,
      cloudModel: cloud == null ? null : (await ref.read(aiModelChoiceProvider(cloud).future)).current.apiName,
      onDevice: ref.read(onDeviceAvailabilityProvider) ?? OnDeviceStatus.unsupported,
      suggestions: settings.suggestions,
    );
  }

  Future<AiImportCheck> checkImport() async {
    final result = await Supabase.instance.client.rpc('ai_import_check');
    return AiImportCheck.fromJson(Map<String, dynamic>.from(result as Map));
  }

  Future<void> uploadFile(String path, Uint8List bytes, String contentType) => Supabase.instance.client.storage
      .from(kAiImportBucket)
      .uploadBinary(path, bytes, fileOptions: FileOptions(contentType: contentType));

  Future<void> removeFiles(List<String> paths) => Supabase.instance.client.storage.from(kAiImportBucket).remove(paths);

  Future<String> startImport(String importId, {String? requestedType, ImportSource? source}) =>
      callStartAiImport(importId, requestedType: requestedType, source: source);

  /// Opens the job for a run with the lifter's own key and returns its ID. The
  /// server refuses a [model] this lifter can't use (`model_unavailable`).
  Future<String> beginRun({
    required String importId,
    required CloudAiProvider provider,
    String? requestedType,
    ImportSource? source,
    String? model,
  }) async {
    final jobId = await Supabase.instance.client.rpc(
      'ai_import_begin',
      params: {
        'p_import_id': importId,
        'p_provider': provider.id,
        'p_requested_type': requestedType,
        'p_source': source?.toJson(),
        'p_model': model,
      },
    );
    return jobId as String;
  }

  /// Reads [pages] with [modelName] through the import pipeline, retrying
  /// provider outages the way `generateWithRoute` does.
  Future<ImportRunOutcome> readFiles({
    required String modelName,
    required CloudAiProvider provider,
    required List<ImportPage> pages,
    required CancellationToken cancel,
    String? requestedType,
  }) async {
    final ai = await ref.read(genkitProvider.future);
    final exercises = await ref.read(exercisesProvider.future);
    return runImport(
      ai,
      modelName: modelName,
      files: [for (final p in pages) ImportFile(p.bytes, name: p.name)],
      catalog: [
        for (final e in exercises)
          CatalogExercise(
            id: e.id,
            name: e.name,
            aliases: e.aliases,
            isPredefined: e.isPredefined,
            retiredAt: e.retiredAt?.toIso8601String(),
            createdAt: e.createdAt?.toUtc().toIso8601String(),
          ),
      ],
      requestedType: ImportType.values.where((t) => t.name == requestedType).firstOrNull,
      cancel: cancel,
      use: [
        retry(
          maxRetries: 3,
          statuses: const [StatusCode.unavailable, StatusCode.deadlineExceeded, StatusCode.internal],
          initialDelay: const Duration(seconds: 2),
          maxDelay: const Duration(seconds: 20),
        ),
      ],
    ).timeout(_readTimeout);
  }

  /// Stores the result on the begun job, which becomes `ready`.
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
    await Supabase.instance.client.rpc(
      'ai_import_save_result',
      params: {
        'p_import_id': importId,
        'p_detected_type': detectedType,
        'p_result': result,
        'p_provider': provider.id,
        'p_requested_type': requestedType,
        'p_model': model,
        'p_input_tokens': inputTokens,
        'p_output_tokens': outputTokens,
        'p_job_id': jobId,
      },
    );
  }

  Future<void> failRun(String jobId, String failureCode) =>
      Supabase.instance.client.rpc('ai_import_fail', params: {'p_job_id': jobId, 'p_failure_code': failureCode});

  Future<void> cancelJob(String jobId) =>
      Supabase.instance.client.rpc('ai_import_cancel', params: {'p_job_id': jobId});

  Future<void> keepScreenOn(bool on) => on ? WakelockPlus.enable() : WakelockPlus.disable();

  /// Sends an unexpected failure to Sentry (`reportImportError`).
  Future<void> reportError(
    Object error,
    StackTrace stackTrace, {
    required ImportErrorStage stage,
    required String provider,
    String? failureCode,
    SentryLevel level = SentryLevel.error,
  }) => reportImportError(error, stackTrace, stage: stage, provider: provider, failureCode: failureCode, level: level);
}

/// How long one import's read may take. A long program is read in parts, a
/// few minutes each, so this is well past one reply, but short of
/// [kOwnKeyMaxJobSeconds], when the server would mark the job abandoned.
const _readTimeout = Duration(minutes: 15);

/// The job's failure code for an own-key error.
String _failureCode(AiProviderException error) => switch (error.code) {
  AiErrorCode.invalidKey => 'key_refused',
  AiErrorCode.billing => 'quota',
  AiErrorCode.tooLong => 'timeout',
  _ => 'model_error',
};

/// What the lifter sees when a local run fails with [error]. The wording
/// follows the mockups' "other causes" note; the provider's error never shows.
ImportFailure importFailureFor(AiProviderException error, CloudAiProvider provider) {
  final name = provider.label;
  return switch (error.code) {
    AiErrorCode.invalidKey => ImportFailure(
      "$name didn't accept your key",
      'Check the key in AI assistant settings, then try again. Your files are still on this device.',
      action: ImportFailureAction.checkKey,
    ),
    AiErrorCode.billing => ImportFailure(
      'Your $name quota is used up for now',
      'Your $name account is out of credit or over its usage limit. Try again later, '
          'or choose another provider in AI assistant settings.',
      action: ImportFailureAction.switchProvider,
    ),
    AiErrorCode.rateLimited => ImportFailure('$name is busy', 'Try again in a minute.'),
    AiErrorCode.network => const ImportFailure(
      "You're offline",
      'Your files are saved on this device. Try again when you\'re back online.',
    ),
    AiErrorCode.tooLong => ImportFailure(
      'Too much to import in one go',
      'There was more in these files than $name can take at once. '
          'Split the file and import a few weeks at a time.',
      action: ImportFailureAction.none,
    ),
    AiErrorCode.modelNotFound => ImportFailure(
      "Your $name key can't use this model",
      'Choose another model in AI assistant, then try again. Your files are still on this device.',
      action: ImportFailureAction.changeModel,
    ),
    _ => ImportFailure("The import didn't finish", error.message),
  };
}

String _rejectionMessage(ImportFileRejected e, CloudAiProvider provider) {
  final name = e.file?.name == null ? 'One of the files' : '"${e.file!.name}"';
  return switch (e.problem) {
    ImportFileProblem.tooLarge || ImportFileProblem.tooLargeInTotal =>
      'These files are larger than ${provider.label} takes in one import. Remove some and try again.',
    ImportFileProblem.tooMany || ImportFileProblem.tooManyPages =>
      'That\'s more pages than ${provider.label} takes in one import. Remove some and try again.',
    ImportFileProblem.encrypted => '$name is password protected. Remove the password and try again.',
    ImportFileProblem.mixed => 'An import is either PDFs or images, not both.',
    _ => '$name isn\'t a JPEG, PNG, WebP or PDF.',
  };
}
