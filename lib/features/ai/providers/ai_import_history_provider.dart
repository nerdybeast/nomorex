import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../auth/providers/auth_provider.dart';
import '../models/ai_import_job.dart';
import '../models/import_list_item.dart';
import '../utils/import_file_cache.dart';
import 'ai_import_intake_provider.dart' show aiImportLimitsProvider;
import 'ai_import_jobs_provider.dart';
import 'ai_import_runs_provider.dart';

part 'ai_import_history_provider.g.dart';

/// Used until the limits arrive: the seeded `max_job_seconds`.
const _defaultMaxJobSeconds = 180;

/// A page of the signed-in user's imports, newest first.
class ImportHistory {
  const ImportHistory({required this.jobs, required this.hasMore, required this.showDiscarded});

  final List<AiImportJob> jobs;
  final bool hasMore;
  final bool showDiscarded;
}

/// Every import the user has run, for the import screen's list: every
/// status but `replaced` (a run that was run again), and `discarded` only
/// when asked for. Read [kImportHistoryPage] at a time.
///
/// Re-reads whenever [aiImportJobsProvider] does, which is what every status
/// change (start, accept, discard, Realtime, app resume) already prompts, so
/// nothing needs to invalidate this one as well.
@Riverpod(keepAlive: true)
class AiImportHistoryNotifier extends _$AiImportHistoryNotifier {
  int _limit = kImportHistoryPage;
  bool _showDiscarded = false;

  @override
  Future<ImportHistory> build() async {
    final user = ref.watch(currentAuthUserProvider);
    if (user == null) return const ImportHistory(jobs: [], hasMore: false, showDiscarded: false);
    // Only for its changes: see the class comment.
    ref.watch(aiImportJobsProvider);
    final jobs = await fetchHistory(user.id, limit: _limit + 1, includeDiscarded: _showDiscarded);
    return ImportHistory(
      jobs: jobs.take(_limit).toList(),
      hasMore: jobs.length > _limit,
      showDiscarded: _showDiscarded,
    );
  }

  Future<void> loadMore() async {
    _limit += kImportHistoryPage;
    ref.invalidateSelf();
    await future;
  }

  Future<void> setShowDiscarded(bool show) async {
    if (_showDiscarded == show) return;
    _showDiscarded = show;
    ref.invalidateSelf();
    await future;
  }

  // Network calls, split out so tests can override them.

  Future<List<AiImportJob>> fetchHistory(String userId, {required int limit, required bool includeDiscarded}) async {
    final rows = await Supabase.instance.client
        .from('ai_import_jobs')
        .select(AiImportJob.historyColumns)
        .eq('user_id', userId)
        .not('status', 'in', includeDiscarded ? '(replaced)' : '(replaced,discarded)')
        .order('started_at', ascending: false)
        .limit(limit);
    return [for (final row in rows) AiImportJob.fromJson(row)];
  }
}

const kImportHistoryPage = 30;

int _maxJobSeconds(Ref ref) => ref.watch(aiImportLimitsProvider).value?.maxJobSeconds ?? _defaultMaxJobSeconds;

/// The import screen's rows: [aiImportHistoryProvider] with the runs on
/// this device laid over it. Loading or failed only while the history is
/// and nothing runs here.
@Riverpod(keepAlive: true)
AsyncValue<List<ImportListItem>> importList(Ref ref) {
  final runs = ref.watch(aiImportRunsProvider);
  final cached = ref.watch(cachedImportIdsProvider).value ?? const {};
  final history = ref.watch(aiImportHistoryProvider);
  final failures = ref.read(aiImportRunsProvider.notifier).failures;
  List<ImportListItem> items(List<AiImportJob> jobs) => importListItems(
    jobs: jobs,
    runs: runs,
    cachedIds: cached,
    now: DateTime.now(),
    maxJobSeconds: _maxJobSeconds(ref),
    failures: failures,
  );
  return switch (history) {
    AsyncValue(:final value?) => AsyncData(items(value.jobs)),
    AsyncError(:final error, :final stackTrace) when runs.isEmpty => AsyncError(error, stackTrace),
    AsyncError() => AsyncData(items(const [])),
    _ when runs.isNotEmpty => AsyncData(items(const [])),
    _ => const AsyncLoading(),
  };
}

/// What the sidebar lists: imports running or waiting for review, from the
/// open jobs Home reads and the runs on this device.
@Riverpod(keepAlive: true)
List<ImportListItem> activeImports(Ref ref) {
  final runs = ref.watch(aiImportRunsProvider);
  final cached = ref.watch(cachedImportIdsProvider).value ?? const {};
  final jobs = ref.watch(aiImportJobsProvider).value ?? const [];
  return importListItems(
    jobs: jobs,
    runs: runs,
    cachedIds: cached,
    now: DateTime.now(),
    maxJobSeconds: _maxJobSeconds(ref),
  ).where((i) => i.state.isRunning || i.state == ImportItemState.ready).toList();
}
