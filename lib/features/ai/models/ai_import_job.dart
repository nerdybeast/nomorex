/// What the app shows for an import job. Differs from the stored status in
/// one way: a job still `processing` past the longest possible run is shown
/// as failed, because its worker is dead even if the sweep hasn't marked it.
enum AiImportJobState { processing, ready, failed }

/// Shown when files read for PRs had none.
const kNoPrsFoundMessage =
    "These files have no lifted weights that look like PRs. If it's a training plan, read it as one instead.";

/// How long a run with the lifter's own key may stay `processing` before it
/// counts as dead. The server's `ai_import_run_deadline()` uses the same 20
/// minutes, and the app's read gives up before it (`AiImportRunsNotifier`).
const kOwnKeyMaxJobSeconds = 1200;

/// One row of `ai_import_jobs`: a single AI run over an import's files.
/// The extracted result lives in `ai_import_results`, read only on review.
class AiImportJob {
  const AiImportJob({
    required this.id,
    required this.importId,
    required this.status,
    required this.startedAt,
    this.requestedType,
    this.detectedType,
    this.failureCode,
    this.finishedAt,
    this.provider = 'hosted',
    this.source,
    this.acceptedWorkoutId,
    this.acceptedProgramId,
    this.savedName,
    this.resultTitle,
    this.prCount,
  });

  factory AiImportJob.fromJson(Map<String, dynamic> json) => AiImportJob(
    id: json['id'] as String,
    importId: json['import_id'] as String,
    status: json['status'] as String,
    startedAt: DateTime.parse(json['started_at'] as String),
    requestedType: json['requested_type'] as String?,
    detectedType: json['detected_type'] as String?,
    failureCode: json['failure_code'] as String?,
    finishedAt: json['finished_at'] == null ? null : DateTime.parse(json['finished_at'] as String),
    provider: json['provider'] as String? ?? 'hosted',
    source: ImportSource.fromJson(json['source']),
    acceptedWorkoutId: json['accepted_workout_id'] as String?,
    acceptedProgramId: json['accepted_program_id'] as String?,
    savedName: _embedded(json['saved_workout'], 'title') ?? _embedded(json['saved_program'], 'name'),
    resultTitle: _embedded(json['result'], 'title'),
    prCount: json['accepted_pr_count'] as int? ?? int.tryParse(_embedded(json['result'], 'prCount') ?? ''),
  );

  /// The columns [AiImportJob.fromJson] reads.
  static const columns = 'id, import_id, status, started_at, requested_type, detected_type, failure_code, finished_at, '
      'provider';

  /// [columns] plus what the import list shows: the files, and the title of
  /// the result or of what it was saved as. Only the result's title is read,
  /// never the whole payload.
  static const historyColumns =
      '$columns, source, accepted_workout_id, accepted_program_id, accepted_pr_count, '
      'saved_workout:workouts!accepted_workout_id(title), saved_program:programs!accepted_program_id(name), '
      'result:ai_import_results(title:payload->>title, prCount:payload->>prCount)';

  final String id;
  final String importId;

  /// `processing`, `ready`, `failed`, `accepted`, `discarded` or `replaced`.
  final String status;
  final DateTime startedAt;
  final String? requestedType;
  final String? detectedType;
  final String? failureCode;
  final DateTime? finishedAt;

  /// Who read it: `hosted` (the `ai` function), or the app itself with the
  /// lifter's own key (`anthropic`, `openai`, `gemini`) or on device.
  final String provider;

  /// What was imported, when the run recorded it.
  final ImportSource? source;

  /// What an accepted import was saved as (one of the two), while it exists.
  final String? acceptedWorkoutId;
  final String? acceptedProgramId;

  /// The saved workout's or program's name, as it is now.
  final String? savedName;

  /// The title the model gave a ready import.
  final String? resultTitle;

  /// How many PRs a PR import saved, or found while it waits for review.
  final int? prCount;

  /// Whether the import has a name of its own yet: what it was saved as, or
  /// the title it was read with.
  bool get hasTitle => [savedName, resultTitle].any((n) => n != null && n.trim().isNotEmpty);

  /// What the import list calls this import: what it became, else its files.
  String get displayName {
    for (final name in [savedName, resultTitle]) {
      if (name != null && name.trim().isNotEmpty) return name.trim();
    }
    final files = source?.label;
    if (prCount case final n?) {
      final prs = n == 1 ? '1 PR' : '$n PRs';
      return files == null ? prs : '$prs from $files';
    }
    return files ?? 'Import';
  }

  /// `workout`, `program` or `prs`: what the user asked for, else what was
  /// found.
  String? get type => requestedType ?? detectedType;

  bool get isPrs => type == 'prs';

  /// It read the files for PRs and found none.
  bool get noPrsFound => isPrs && status == 'failed' && failureCode == 'no_workout_found';

  /// When a processing job is treated as dead: [maxJobSeconds] for a hosted
  /// run, [kOwnKeyMaxJobSeconds] for one read in the app, which can read a
  /// long program in parts. Matches `ai_import_run_deadline()` on the server.
  DateTime deadline(int maxJobSeconds) =>
      startedAt.add(Duration(seconds: provider == 'hosted' ? maxJobSeconds : kOwnKeyMaxJobSeconds));

  /// Still processing, but past the longest possible run.
  bool isStale(DateTime now, int maxJobSeconds) => status == 'processing' && !now.isBefore(deadline(maxJobSeconds));

  /// The state to show, or null for a job that's finished with (accepted,
  /// discarded or replaced) and shouldn't be shown at all.
  AiImportJobState? state(DateTime now, int maxJobSeconds) => switch (status) {
    'processing' => isStale(now, maxJobSeconds) ? AiImportJobState.failed : AiImportJobState.processing,
    'ready' => AiImportJobState.ready,
    'failed' => AiImportJobState.failed,
    _ => null,
  };

  /// Only `ready` and `failed` jobs can be discarded; a stale job is still
  /// `processing` on the server until the sweep marks it.
  bool get canDiscard => status == 'ready' || status == 'failed';

  /// Why a failed job failed, in the user's terms.
  String failureMessage(DateTime now, int maxJobSeconds) {
    if (isStale(now, maxJobSeconds)) return 'The import stopped before it finished. Try again.';
    return switch (failureCode) {
      'no_workout_found' when isPrs => kNoPrsFoundMessage,
      'no_workout_found' => "We couldn't find a workout or program in those files.",
      'invalid_file' => "One of the files wasn't a JPEG, PNG, WebP or PDF, or was over the size limit.",
      'unreadable_file' => "The files couldn't be read. A password-protected PDF can't be imported.",
      'timeout' when isPrs => 'There was too much in these files to read in one go. Import a few pages at a time.',
      'timeout' => 'There was too much in these files to import in one go. Split the file and import a few weeks at a time.',
      'model_error' => 'The AI service was unavailable. Try again later.',
      'key_refused' => "${_providerLabel ?? 'Your AI'} didn't accept your key. Check it in AI assistant settings.",
      'quota' => 'Your ${_providerLabel ?? 'AI'} account is out of credit or over its usage limit.',
      'invalid_output' => "The AI's answer couldn't be read. Trying again usually works.",
      'abandoned' => 'The import stopped before it finished. Try again.',
      _ => 'Something went wrong reading the import. Try again.',
    };
  }
}

/// The provider's name for messages, for a run with the lifter's own key.
extension on AiImportJob {
  String? get _providerLabel => switch (provider) {
    'anthropic' => 'Claude',
    'openai' => 'ChatGPT',
    'gemini' => 'Gemini',
    _ => null,
  };
}

/// An embedded row's [field], whether PostgREST returned an object or a list.
String? _embedded(Object? value, String field) {
  final row = value is List ? value.firstOrNull : value;
  return row is Map ? row[field] as String? : null;
}

/// What an import read: photos or PDFs, how many, and the PDFs' names.
/// Stored on the job as `source`, so a run has a name before it has a title.
class ImportSource {
  const ImportSource({required this.isPdf, required this.count, this.names = const []});

  final bool isPdf;
  final int count;

  /// File names, where the files had them (PDFs; photos are numbered).
  final List<String> names;

  static ImportSource? fromJson(Object? json) {
    if (json is! Map) return null;
    final count = (json['count'] as num?)?.toInt();
    final kind = json['kind'];
    if (count == null || (kind != 'images' && kind != 'pdfs')) return null;
    final names = json['names'];
    return ImportSource(
      isPdf: kind == 'pdfs',
      count: count,
      names: names is List ? [for (final n in names) if (n is String && n.isNotEmpty) n] : const [],
    );
  }

  Map<String, dynamic> toJson() => {
    'kind': isPdf ? 'pdfs' : 'images',
    'count': count,
    if (names.isNotEmpty) 'names': names.take(20).map((n) => n.length > 120 ? n.substring(0, 120) : n).toList(),
  };

  /// "week-1.pdf + 3 more", "3 photos", "1 PDF".
  String get label {
    if (names.isNotEmpty) {
      final rest = count - 1;
      return rest > 0 ? '${names.first} + $rest more' : names.first;
    }
    if (isPdf) return count == 1 ? '1 PDF' : '$count PDFs';
    return count == 1 ? '1 photo' : '$count photos';
  }
}
