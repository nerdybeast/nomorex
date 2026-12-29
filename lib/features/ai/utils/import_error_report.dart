import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/ai_provider_exception.dart';

/// Where in an import an error happened, sent to Sentry as the
/// `ai_import.stage` tag.
enum ImportErrorStage {
  /// The hosted path's `ai_import_check()`.
  check,

  /// The hosted path's upload to Storage.
  upload,

  /// The hosted path's call to `startAiImport` (and Try again on a hosted job).
  start,

  /// An own-key run: opening its job, the model call, saving the result.
  localRun,

  /// Recording a run's outcome on its job (`ai_import_fail`, `ai_import_cancel`).
  recordOutcome,

  /// Keeping the files on this device for a retry.
  cacheFiles,
}

/// The model answered, but the answer couldn't be read as an import. Reported
/// as a warning so a prompt or parser that stops matching a model shows up.
/// Carries nothing of the answer, which holds the lifter's program.
class ImportOutputUnreadable implements Exception {
  const ImportOutputUnreadable();

  @override
  String toString() => "ImportOutputUnreadable: the model's answer couldn't be read as an import";
}

/// The device didn't reach the server or the provider: the lifter's
/// connection, not a fault worth reporting.
bool isConnectivityError(Object error) => switch (error) {
  http.ClientException() || TimeoutException() => true,
  // Storage wraps a request that never got a response with the error's type
  // name as its status code; one that did has the HTTP status.
  StorageException(:final statusCode) => statusCode != null && int.tryParse(statusCode) == null,
  _ => false,
};

/// Whether an own-key run's model error is one to report. The lifter can act
/// on the rest (key, credit, rate limit, connection, length), and a refusal
/// or an outage is the provider's, not ours.
bool shouldReportModelError(AiProviderException error) =>
    error.code == AiErrorCode.unknown || error.code == AiErrorCode.modelNotFound;

/// Reports an unexpected import failure to Sentry, tagged with its [stage]
/// and the provider (`hosted`, or the lifter's own: `anthropic`, `openai`,
/// `gemini`). Never pass anything the lifter wrote or a file name: tags are
/// codes only. Keys in the error text are scrubbed by `beforeSend`.
Future<void> reportImportError(
  Object error,
  StackTrace stackTrace, {
  required ImportErrorStage stage,
  required String provider,
  String? failureCode,
  SentryLevel level = SentryLevel.error,
}) async {
  // An own-key failure is wrapped; its cause is what tells failures apart.
  final reported = error is AiProviderException ? error.cause ?? error : error;
  await Sentry.captureException(
    reported,
    stackTrace: stackTrace,
    withScope: (scope) async {
      scope.level = level;
      await scope.setTag('feature', 'ai_import');
      await scope.setTag('ai_import.stage', stage.name);
      await scope.setTag('ai_import.provider', provider);
      if (failureCode != null) await scope.setTag('ai_import.failure_code', failureCode);
      if (error is AiProviderException) await scope.setTag('ai_import.error_code', error.code.name);
    },
  );
}
