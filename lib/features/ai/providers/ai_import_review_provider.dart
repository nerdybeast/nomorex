import 'package:intl/intl.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../auth/providers/auth_provider.dart';
import '../../exercises/providers/exercises_provider.dart';
import '../../personal_bests/providers/personal_bests_provider.dart';
import '../../programs/providers/programs_provider.dart';
import '../../workouts/providers/one_rep_max_provider.dart';
import '../../workouts/providers/workouts_provider.dart';
import '../models/ai_import_result.dart';
import '../models/pr_import_result.dart';
import 'ai_import_intake_provider.dart';
import 'ai_import_jobs_provider.dart';
import '../../analytics/analytics.dart';
import '../../analytics/providers/analytics_provider.dart';

part 'ai_import_review_provider.g.dart';

/// One import job as the review screen needs it: its status and, once ready,
/// what was read.
class AiImportReview {
  const AiImportReview({
    required this.jobId,
    required this.importId,
    required this.status,
    this.type,
    this.result,
    this.prs,
    this.acceptedWorkoutId,
    this.acceptedProgramId,
    this.acceptedPrCount,
    this.provider = 'hosted',
  });

  factory AiImportReview.fromJson(Map<String, dynamic> json) {
    // A one-to-one embed comes back as an object, but tolerate a list.
    final embedded = json['ai_import_results'];
    final row = embedded is List ? embedded.firstOrNull : embedded;
    final stored = row is Map ? row['payload'] : null;
    final payload = stored is Map ? Map<String, dynamic>.from(stored) : null;
    final forPrs = payload?['type'] == 'prs';
    return AiImportReview(
      jobId: json['id'] as String,
      importId: json['import_id'] as String,
      status: json['status'] as String,
      type: (json['requested_type'] ?? json['detected_type']) as String?,
      result: payload == null || forPrs ? null : AiImportResult.fromJson(payload),
      prs: payload != null && forPrs ? PrImportResult.fromJson(payload) : null,
      acceptedWorkoutId: json['accepted_workout_id'] as String?,
      acceptedProgramId: json['accepted_program_id'] as String?,
      acceptedPrCount: json['accepted_pr_count'] as int?,
      provider: json['provider'] as String? ?? 'hosted',
    );
  }

  static const columns =
      'id, import_id, status, provider, requested_type, detected_type, accepted_workout_id, '
      'accepted_program_id, accepted_pr_count, ai_import_results(payload)';

  final String jobId;
  final String importId;
  final String status;
  final String? type;

  /// Present only while the job is `ready`; the result is deleted once the
  /// job is accepted, discarded or replaced. A PR import has [prs] instead.
  final AiImportResult? result;
  final PrImportResult? prs;
  final String? acceptedWorkoutId;
  final String? acceptedProgramId;

  /// How many PRs an accepted PR import saved.
  final int? acceptedPrCount;

  /// `hosted`, or the provider the app read it with (see `AiImportJob.provider`).
  final String provider;

  /// Read in the app with the lifter's key, so a re-run needs this device's
  /// copy of the files rather than the uploaded ones.
  bool get ranOnDevice => provider != 'hosted';
}

/// Where an accepted import was saved. Exactly one is set.
typedef AcceptedImport = ({String? workoutId, String? programId, int? prCount});

/// One import's review: the job and its result, plus the three ways out of a
/// review (accept, re-run as the other type, discard). Null when the job
/// doesn't exist or isn't the signed-in user's.
@riverpod
class AiImportReviewNotifier extends _$AiImportReviewNotifier {
  @override
  Future<AiImportReview?> build(String jobId) async {
    final user = ref.watch(currentAuthUserProvider);
    if (user == null) return null;
    return fetchReview(jobId);
  }

  /// Saves the reviewed import and returns what it became. Safe to retry:
  /// accepting an already accepted job returns the same item.
  Future<AcceptedImport> accept(Map<String, dynamic> reviewed) async {
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final saved = await acceptImport(jobId, reviewed, today);
    ref.read(analyticsProvider).logEvent(AnalyticsEvents.aiImportAccepted, {
      'content_type': saved.prCount != null ? 'prs' : (saved.programId != null ? 'program' : 'workout'),
      'provider': state.value?.provider ?? 'hosted',
    });
    // Saved, so the uploaded files aren't needed again.
    if (state.value?.importId case final importId?) {
      await ref.read(aiImportJobsProvider.notifier).removeImportFiles(importId);
    }
    // Accept can create custom exercises as well as the item itself.
    ref.invalidate(workoutsProvider);
    ref.invalidate(programsProvider);
    ref.invalidate(exercisesProvider);
    if (saved.prCount != null) {
      ref.invalidate(personalBestsProvider);
      ref.invalidate(oneRepMaxProvider);
      ref.invalidate(oneRepMaxByNameProvider);
    }
    ref.invalidate(aiImportJobsProvider);
    return saved;
  }

  /// Reads the same uploaded files again as [type] on the hosted path (a run
  /// with the lifter's own key re-runs through `rerunFromCache` on the
  /// import screen instead). Uses one of the user's imports,
  /// and replaces this job, whose result is deleted. Returns the new job ID.
  Future<String> rerunAs(String importId, String type) async {
    final newJobId = await startImport(importId, type);
    ref.read(analyticsProvider).logEvent(AnalyticsEvents.aiImportStarted, {
      'requested_type': type,
      'rerun': 1,
      'provider': 'hosted',
    });
    ref.invalidate(aiImportJobsProvider);
    return newJobId;
  }

  Future<void> discard() =>
      ref.read(aiImportJobsProvider.notifier).discard(jobId, importId: state.value?.importId);

  // Network calls, split out so tests can override them.

  Future<AiImportReview?> fetchReview(String jobId) async {
    final row = await Supabase.instance.client
        .from('ai_import_jobs')
        .select(AiImportReview.columns)
        .eq('id', jobId)
        .maybeSingle();
    return row == null ? null : AiImportReview.fromJson(row);
  }

  Future<AcceptedImport> acceptImport(String jobId, Map<String, dynamic> reviewed, String today) async {
    final result = await Supabase.instance.client.rpc(
      'ai_import_accept',
      params: {'p_job_id': jobId, 'p_reviewed': reviewed, 'p_today': today},
    );
    final map = result as Map;
    return (
      workoutId: map['workout_id'] as String?,
      programId: map['program_id'] as String?,
      prCount: map['pr_count'] as int?,
    );
  }

  Future<String> startImport(String importId, String type) => callStartAiImport(importId, requestedType: type);
}
