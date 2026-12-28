import 'package:intl/intl.dart';

import '../core/ai_provider.dart';
import '../providers/ai_import_runs_provider.dart';
import 'ai_import_job.dart';

/// Where an import ended up, as the import list shows it.
enum ImportItemState {
  /// Hosted: the files are uploading, or the import is starting.
  uploading,

  /// The model is reading the files.
  reading,

  /// Read, waiting for the lifter to review it.
  ready,

  /// Reviewed and saved as a workout, program or PRs.
  saved,

  /// It didn't produce anything ([ImportListItem.failureMessage] says why).
  failed,

  /// The lifter stopped it.
  cancelled,

  /// A run with the lifter's own key that NoMoreX was closed during.
  stopped,

  /// Dismissed without saving. Hidden unless asked for.
  discarded;

  bool get isRunning => this == uploading || this == reading;
  bool get didntFinish => this == failed || this == cancelled || this == stopped;

  /// Went wrong, as opposed to stopped by the lifter.
  bool get isFailure => this == failed || this == stopped;
}

/// The import list's filters.
enum ImportFilter {
  all('All'),
  running('Running'),
  toReview('To review'),
  saved('Saved'),
  failed('Failed');

  const ImportFilter(this.label);
  final String label;

  bool matches(ImportItemState state) => switch (this) {
    all => true,
    running => state.isRunning,
    toReview => state == ImportItemState.ready,
    saved => state == ImportItemState.saved,
    failed => state.isFailure,
  };
}

/// When an import started, for the list: "Today 9:41 AM", "Nov 27".
String importStartedLabel(DateTime startedAt, DateTime now) {
  final local = startedAt.toLocal();
  final today = DateTime(now.year, now.month, now.day);
  if (!local.isBefore(today)) return 'Today ${DateFormat.jm().format(local)}';
  if (local.year == now.year) return DateFormat.MMMd().format(local);
  return DateFormat.yMMMd().format(local);
}

/// An untitled import's name, told apart from others by when it started:
/// "3 photos · 9:41 AM", "meet-prep.pdf · Nov 24".
String _untitled(String label, DateTime startedAt, DateTime now) {
  final local = startedAt.toLocal();
  final today = DateTime(now.year, now.month, now.day);
  final when = local.isBefore(today) ? importStartedLabel(startedAt, now) : DateFormat.jm().format(local);
  return '$label · $when';
}

/// One import in the list: a job, a run on this device, or both while a
/// run with a job is still going.
class ImportListItem {
  const ImportListItem({
    required this.importId,
    required this.name,
    String? shortName,
    required this.state,
    required this.startedAt,
    this.job,
    this.run,
    this.filesHere = false,
    this.failureMessage,
  }) : shortName = shortName ?? name;

  final String importId;

  /// [name] without the start time an untitled import carries, for where the
  /// time is shown beside it (the desktop table's Started column).
  final String shortName;

  /// What it became ("Hypertrophy Block A"), else its files ("3 photos").
  final String name;
  final ImportItemState state;
  final DateTime startedAt;

  /// The job row, once it has one.
  final AiImportJob? job;

  /// The run on this device, while it's uploading or reading here, or after
  /// it stopped before it had a job.
  final ImportRun? run;

  /// This device still has the files of a run with the lifter's own key.
  final bool filesHere;

  /// Why it didn't finish, in the lifter's terms.
  final String? failureMessage;

  String? get jobId => job?.id ?? run?.jobId;

  bool get isHosted => run != null ? !run!.isLocal : (job?.provider ?? 'hosted') == 'hosted';

  /// Who read it: "NoMoreX AI", or "Claude, your key".
  String get readBy {
    if (isHosted) return 'NoMoreX AI';
    final label = run?.provider?.label ?? CloudAiProvider.fromId(job?.provider ?? '')?.label;
    return label == null ? 'On this device' : '$label, your key';
  }

  /// `workout`, `program` or `prs`, once known.
  String? get type => job?.type ?? run?.requestedType;

  bool get isPrs => type == 'prs';

  /// Read for PRs, and there were none: reading the files again the same way
  /// won't help, but reading them as training might.
  bool get noPrsFound => state == ImportItemState.failed && (job?.noPrsFound ?? false);

  /// Upload progress (0–1) while uploading; null when unknown.
  double? get uploadProgress {
    final r = run;
    if (r == null || r.phase != ImportRunPhase.uploading || r.pages.isEmpty) return null;
    return r.uploaded / r.pages.length;
  }

  /// The status line: "Uploading 2 of 3", "Reading with Claude",
  /// "Saved as a program".
  String get statusLabel => switch (state) {
    ImportItemState.uploading => switch (run) {
      ImportRun(phase: ImportRunPhase.starting) => 'Starting',
      final r? when r.pages.length > 1 => 'Uploading ${(r.uploaded + 1).clamp(1, r.pages.length)} of ${r.pages.length}',
      _ => 'Uploading',
    },
    ImportItemState.reading => run?.phase == ImportRunPhase.saving
        ? 'Saving'
        : isPrs
        ? 'Reading PRs'
        : isHosted
        ? 'Reading'
        : 'Reading with ${run?.provider?.label ?? CloudAiProvider.fromId(job?.provider ?? '')?.label ?? 'your AI'}',
    ImportItemState.ready => 'Ready to review',
    ImportItemState.saved when isPrs => 'Saved',
    ImportItemState.saved => type == 'workout' ? 'Saved as a workout' : 'Saved as a program',
    ImportItemState.failed when noPrsFound => 'No PRs found',
    ImportItemState.failed => run?.failure?.title ?? 'Failed',
    ImportItemState.cancelled => 'Cancelled',
    ImportItemState.stopped => 'Stopped',
    ImportItemState.discarded => 'Discarded',
  };

  /// The workout or program it was saved as, while that still exists.
  String? get savedWorkoutId => job?.acceptedWorkoutId;
  String? get savedProgramId => job?.acceptedProgramId;

  bool get canCancel => state.isRunning && run?.phase != ImportRunPhase.saving;

  /// Whether the same files can be read again: a hosted import's are still
  /// uploaded; one with the lifter's key needs this device's copy.
  bool get canTryAgain {
    if (!state.didntFinish) return false;
    if (run case final r? when r.phase == ImportRunPhase.failed) return r.failure?.action != ImportFailureAction.none;
    return isHosted || filesHere;
  }

  bool get canDiscard => state == ImportItemState.ready || state.didntFinish;
}

/// The list's items, newest first: every job, with the runs on this device
/// laid over them, and runs that have no job yet.
///
/// A job still `processing` with the lifter's own key that isn't running on
/// this device but whose files are here was cut short by the app closing, so
/// it's [ImportItemState.stopped]; past the longest possible run it's stopped
/// wherever it was started. A hosted one past that is failed, as on Home.
List<ImportListItem> importListItems({
  required List<AiImportJob> jobs,
  required Map<String, ImportRun> runs,
  required Set<String> cachedIds,
  required DateTime now,
  required int maxJobSeconds,
  Map<String, ImportFailure> failures = const {},
}) {
  final items = <ImportListItem>[];
  final listed = <String>{};
  for (final job in jobs) {
    if (job.status == 'replaced' || !listed.add(job.importId)) continue;
    final run = runs[job.importId];
    final live = run != null && run.phase != ImportRunPhase.failed;
    final hosted = job.provider == 'hosted';
    final filesHere = cachedIds.contains(job.importId);
    final stale = job.isStale(now, maxJobSeconds);
    final state = switch (job.status) {
      _ when live => run.phase == ImportRunPhase.uploading || run.phase == ImportRunPhase.starting
          ? ImportItemState.uploading
          : ImportItemState.reading,
      'processing' when hosted => stale ? ImportItemState.failed : ImportItemState.reading,
      'processing' => stale || filesHere ? ImportItemState.stopped : ImportItemState.reading,
      'ready' => ImportItemState.ready,
      'accepted' => ImportItemState.saved,
      'failed' when !hosted && job.failureCode == 'abandoned' => ImportItemState.stopped,
      'failed' => ImportItemState.failed,
      'cancelled' => ImportItemState.cancelled,
      _ => ImportItemState.discarded,
    };
    items.add(
      ImportListItem(
        importId: job.importId,
        name: job.hasTitle ? job.displayName : _untitled(job.displayName, job.startedAt, now),
        shortName: job.displayName,
        state: state,
        startedAt: job.startedAt,
        job: job,
        run: live ? run : null,
        filesHere: filesHere,
        failureMessage: switch (state) {
          ImportItemState.failed => failures[job.importId]?.message ?? job.failureMessage(now, maxJobSeconds),
          ImportItemState.stopped =>
            'NoMoreX was closed while ${CloudAiProvider.fromId(job.provider)?.label ?? 'the AI'} was reading.',
          _ => null,
        },
      ),
    );
  }
  for (final run in runs.values) {
    if (listed.contains(run.importId)) continue;
    final state = switch (run.phase) {
      ImportRunPhase.uploading || ImportRunPhase.starting => ImportItemState.uploading,
      ImportRunPhase.reading || ImportRunPhase.saving => ImportItemState.reading,
      ImportRunPhase.failed => ImportItemState.failed,
    };
    items.add(
      ImportListItem(
        importId: run.importId,
        name: _untitled(run.source.label, run.startedAt, now),
        shortName: run.source.label,
        state: state,
        startedAt: run.startedAt,
        run: run,
        filesHere: run.isLocal,
        failureMessage: run.failure?.message,
      ),
    );
  }
  items.sort((a, b) => b.startedAt.compareTo(a.startedAt));
  return items;
}
