import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../providers/workout_detail_provider.dart';
import '../widgets/elapsed_timer.dart';
import '../widgets/live_set_row.dart';
import '../models/workout.dart';
import '../models/workout_exercise.dart';
import '../models/workout_set.dart';
import '../providers/one_rep_max_provider.dart';
import '../utils/set_resolver.dart';
import '../utils/set_result.dart';
import '../../profile/providers/profile_provider.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/utils/rpe.dart';
import '../../../core/utils/weight_converter.dart';
import '../../../shared/models/one_rep_max.dart';
import '../../../shared/models/set_type.dart';
import '../../../shared/widgets/list_group.dart';
import '../../../shared/widgets/summary_card.dart' show pluralize;
import '../../../shared/widgets/load_failure.dart';

// By the time this screen is reached, WorkoutDetailScreen has already paused
// the workout (via the Finish button), freezing the clock server-side — so
// the duration shown here is static regardless of how long the user spends
// writing notes before tapping Save.
class FinishWorkoutScreen extends ConsumerStatefulWidget {
  const FinishWorkoutScreen({super.key, required this.workoutId});
  final String workoutId;

  @override
  ConsumerState<FinishWorkoutScreen> createState() => _FinishWorkoutScreenState();
}

class _FinishWorkoutScreenState extends ConsumerState<FinishWorkoutScreen> {
  final _notesController = TextEditingController();
  bool _initializedNotes = false;
  bool _busy = false;

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      final notifier = ref.read(workoutDetailProvider(widget.workoutId).notifier);
      final notes = _notesController.text.trim();
      // Awaited rather than read off the screen's watch: the loads saved for
      // unlogged percentage sets must come from loaded 1RMs, never an empty
      // map that happened not to have loaded yet.
      final workout = await ref.read(workoutDetailProvider(widget.workoutId).future);
      final byId = await ref.read(oneRepMaxProvider.future);
      final byName = await ref.read(oneRepMaxByNameProvider.future);
      await notifier.finishWorkout(
        sessionNotes: notes.isEmpty ? null : notes,
        resolvedKg: resolvedPercentageLoadsKg(workout.exercises, byExerciseId: byId, byExerciseName: byName),
      );
      // pop, not go(routeWorkoutDetail(...)): this screen is always reached
      // by pushing on top of WorkoutDetailScreen, which go() would discard
      // from the stack — leaving the AppBar with no back button and no
      // shell nav (this route sits outside the shell), a dead end. Popping
      // reveals that same WorkoutDetailScreen, already showing "finished"
      // since finishWorkout() above already refreshed its provider.
      if (mounted) context.pop();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Opens the Log set sheet from a summary line, so a set can still be
  /// corrected, logged or skipped before the workout is saved.
  Future<void> _logFromSummary(WorkoutSet set, String label, double? prescribedKg, String unit) async {
    final result = await showLogSetSheet(context, set: set, unit: unit, setLabel: label, prescribedKg: prescribedKg);
    if (result == null || !mounted) return;
    try {
      await applyLoggedSet(ref.read(workoutDetailProvider(widget.workoutId).notifier), set.id, result);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Couldn't save the log. Try again.")));
      }
    }
  }

  Future<void> _discard() async {
    // Buttons live in `content` (a Column), not `actions` (an OverflowBar):
    // OverflowBar dry-lays-out its children to measure their natural size,
    // and Expanded — needed here for the two buttons to fill the width
    // evenly — asserts when queried for an intrinsic size outside an actual
    // Flex layout pass. A Column gives the inner Row a normal bounded-width
    // layout instead, sidestepping that.
    final tokens = Theme.of(context).extension<NomorexTokens>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discard workout?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'This resets it back to not started. Sets you already logged or skipped stay as they are.',
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    style: tokens?.secondaryButtonStyle,
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    style: tokens?.dangerButtonStyle,
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Discard'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      final notifier = ref.read(workoutDetailProvider(widget.workoutId).notifier);
      await notifier.discardSession();
      if (mounted) context.go(AppConstants.routeWorkouts);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(workoutDetailProvider(widget.workoutId));
    final maxes = ref.watch(oneRepMaxProvider).asData?.value ?? const <String, OneRepMax>{};
    final maxesByName = ref.watch(oneRepMaxByNameProvider).asData?.value ?? const <String, OneRepMax>{};
    final unit = ref.watch(unitPreferenceProvider);
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = Theme.of(context).extension<NomorexTokens>();

    return Scaffold(
      appBar: AppBar(title: const Text('Finish workout')),
      body: detail.whenLoaded(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => LoadFailureView(
          title: "Couldn't load this workout",
          retrying: detail.retrying,
          onRetry: () => ref.invalidate(workoutDetailProvider(widget.workoutId)),
        ),
        data: (workout) {
          if (!_initializedNotes) {
            _notesController.text = workout.sessionNotes ?? '';
            _initializedNotes = true;
          }
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // startedAt is only null for a beat right after a
                      // successful Discard: discardSession() resets the
                      // workout to not-started, and this screen (still
                      // watching the provider) rebuilds with that cleared
                      // data before context.go() finishes navigating away.
                      if (workout.startedAt != null) ...[
                        Text(
                          '${workout.title} · ${formatDate(workout.date)}',
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                        const SizedBox(height: 4),
                        ElapsedTimer(
                          startedAt: workout.startedAt!,
                          totalPausedSeconds: workout.totalPausedSeconds,
                          pausedAt: workout.pausedAt,
                        ),
                        const SizedBox(height: 20),
                      ],
                      FinishSummary(
                        workout: workout,
                        unit: unit,
                        oneRepMaxes: maxes,
                        oneRepMaxesByName: maxesByName,
                        onLog: _busy ? null : (set, label, prescribedKg) => _logFromSummary(set, label, prescribedKg, unit),
                      ),
                      const SizedBox(height: 20),
                      TextField(
                        controller: _notesController,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: const InputDecoration(
                          labelText: 'Notes (optional)',
                          hintText: 'How did it go?',
                        ),
                        minLines: 3,
                        maxLines: 6,
                      ),
                      const SizedBox(height: 24),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton(
                              style: tokens?.dangerButtonStyle,
                              onPressed: _busy ? null : _discard,
                              child: const Text('Discard'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: FilledButton(
                              onPressed: _busy ? null : _save,
                              child: const Text('Save'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// What finishing will save: sets done, skipped and the total load,
/// then every set of every exercise as it will be recorded. A set the lifter
/// didn't log reads "as prescribed"; one they changed says what was
/// prescribed. An open-load set nobody logged has no load to assume, so a
/// card asks for it (saving without it records the reps only). Every line
/// opens the Log set sheet through [onLog].
class FinishSummary extends StatelessWidget {
  const FinishSummary({
    super.key,
    required this.workout,
    required this.unit,
    required this.oneRepMaxes,
    required this.oneRepMaxesByName,
    required this.onLog,
  });

  final Workout workout;
  final String unit;
  final Map<String, OneRepMax> oneRepMaxes;
  final Map<String, OneRepMax> oneRepMaxesByName;

  /// Opens the log sheet for a set (its label, its prescribed load); null
  /// while saving.
  final void Function(WorkoutSet set, String label, double? prescribedKg)? onLog;

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    final p = tokens.palette;
    final u = logUnit(unit);

    final lines = <WorkoutExercise, List<_SummaryLine>>{
      for (final ex in workout.exercises)
        ex: [
          for (final s in ex.sets)
            _SummaryLine.of(
              s,
              ex,
              prescribedWeightKgIn(s, ex, byExerciseId: oneRepMaxes, byExerciseName: oneRepMaxesByName),
            ),
        ],
    };
    // Counted like the workout screen's "2/4 sets": working sets only,
    // unless an exercise has none.
    final counted = [
      for (final e in lines.entries) ...countedSets(e.value, (l) => l.set.setType),
    ];
    final skipped = counted.where((l) => l.result.isSkipped).length;
    final done = counted.length - skipped;
    final volumeKg = counted.fold<double>(0, (sum, l) => sum + l.result.volumeKg);
    final needWeight = [
      for (final ls in lines.values)
        for (final l in ls)
          if (l.needsWeight) l,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Facts(
          key: const Key('finish_summary_facts'),
          cells: [
            ('$done/${counted.length}', 'Sets done'),
            ('$skipped', 'Skipped'),
            (_formatVolume(volumeKg, u), '$u lifted'),
          ],
        ),
        if (needWeight.isNotEmpty) ...[
          const SizedBox(height: 16),
          DecoratedBox(
            key: const Key('finish_needs_weight'),
            decoration: BoxDecoration(
              color: p.primarySubtle,
              border: Border.all(color: p.primaryBorder),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          needWeight.length == 1 ? '1 set needs a weight' : '${needWeight.length} sets need a weight',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${needWeight.first.exercise.exerciseName} ${needWeight.first.label.toLowerCase()} had no '
                          'prescribed load. Add the weight you used, or skip it.',
                          style: tokens.bodySmall.copyWith(color: p.fg1),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  FilledButton(
                    key: const Key('finish_add_weight'),
                    style: tokens.secondaryButtonStyle.copyWith(minimumSize: const WidgetStatePropertyAll(Size(64, 40))),
                    onPressed: onLog == null
                        ? null
                        : () => onLog!(needWeight.first.set, needWeight.first.label, needWeight.first.prescribedKg),
                    child: const Text('Add'),
                  ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(Icons.info_outline, size: 16, color: p.fg3),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                "Sets you didn't log are saved as prescribed. Tap any set to change it.",
                style: tokens.bodySmall,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        for (final e in lines.entries)
          if (e.value.isNotEmpty)
            ListGroup(
              margin: const EdgeInsets.only(bottom: 12),
              header: ColoredBox(
                color: p.bg0,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text(
                            e.key.exerciseName,
                            style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                      Text(
                        () {
                          final c = countedSets(e.value, (l) => l.set.setType);
                          return '${c.where((l) => !l.result.isSkipped).length}/${c.length}';
                        }(),
                        style: tokens.eyebrow.copyWith(letterSpacing: 0),
                      ),
                    ],
                  ),
                ),
              ),
              children: [
                for (final l in e.value)
                  _SummaryRow(
                    line: l,
                    preference: unit,
                    onTap: onLog == null ? null : () => onLog!(l.set, l.label, l.prescribedKg),
                  ),
              ],
            ),
      ],
    );
  }
}

/// One set as the summary shows it.
class _SummaryLine {
  _SummaryLine(this.set, this.exercise, this.prescribedKg, this.number, this.label)
      : result = setResultOf(set, prescribedKg);

  factory _SummaryLine.of(WorkoutSet set, WorkoutExercise exercise, double? prescribedKg) {
    final n = exercise.sets.where((o) => o.setType == set.setType).toList().indexOf(set) + 1;
    final label = set.setType.isWorking ? 'Set $n' : '${set.setType.label} set $n';
    return _SummaryLine(set, exercise, prescribedKg, n, label);
  }

  final WorkoutSet set;
  final WorkoutExercise exercise;
  final double? prescribedKg;
  final int number;
  final String label;
  final SetResult result;

  bool get needsWeight => !result.isSkipped && isOpenLoad(set.weightMode) && result.weightKg == null;
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({required this.line, required this.preference, required this.onTap});

  final _SummaryLine line;

  /// The profile's unit preference: 'kg', 'lbs' or 'both'.
  final String preference;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    final p = tokens.palette;
    final r = line.result;
    final set = line.set;

    final String main;
    final TextStyle mainStyle;
    if (r.isSkipped) {
      main = 'Skipped';
      mainStyle = tokens.bodySmall.copyWith(color: p.fg3);
    } else if (line.needsWeight) {
      main = 'Weight needed';
      mainStyle = tokens.bodySmall.copyWith(color: p.primaryText, fontWeight: FontWeight.w500);
    } else if (r.weightKg == null) {
      main = pluralize(r.reps ?? 0, 'rep');
      mainStyle = tokens.weight.copyWith(color: p.fg1);
    } else {
      main = '${r.reps ?? '?'} × ${formatWeightForPreference(r.weightKg!, preference)}';
      mainStyle = tokens.weight.copyWith(color: p.fg1);
    }

    final tags = <String>[
      if (r.kind == SetResultKind.assumed && !line.needsWeight) 'as prescribed',
      if (r.weightChanged) 'was ${formatWeightForPreference(r.prescribedKg!, preference)}',
      if (r.repsDiffer(set)) 'target ${set.targetReps}${set.targetRepsMax != null ? '–${set.targetRepsMax}' : ''}',
      if (line.needsWeight) pluralize(r.reps ?? 0, 'rep'),
      if (r.rpe case final rpe? when !r.isSkipped) 'RPE ${formatRpe(rpe)}',
    ];
    final asLogged = r.kind == SetResultKind.logged && tags.isEmpty;

    return Semantics(
      button: onTap != null,
      label: '${line.label}: $main${tags.isEmpty ? '' : ', ${tags.join(', ')}'}',
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('finish_set_${set.id}'),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                SizedBox(
                  width: 28,
                  child: Text(
                    set.setType.isWorking ? '${line.number}' : '${set.setType.label[0]}${line.number}',
                    style: tokens.weightXs.copyWith(color: p.fg3),
                  ),
                ),
                Expanded(child: Text(main, style: mainStyle)),
                if (asLogged)
                  Icon(Icons.check, size: 16, color: p.primaryText)
                else if (tags.isNotEmpty)
                  Text(tags.join(' · '), style: Theme.of(context).textTheme.bodySmall!.copyWith(color: p.fg2)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The summary's three numbers in one bordered strip.
class _Facts extends StatelessWidget {
  const _Facts({super.key, required this.cells});

  final List<(String, String)> cells;

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    final p = tokens.palette;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.bg1,
        border: Border.all(color: p.borderDefault),
        borderRadius: BorderRadius.circular(10),
      ),
      child: IntrinsicHeight(
        child: Row(
          children: [
            for (final (i, (value, label)) in cells.indexed) ...[
              if (i > 0) VerticalDivider(width: 1, thickness: 1, color: p.borderSubtle),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(value, style: tokens.stat),
                      Text(label, style: Theme.of(context).textTheme.bodySmall!.copyWith(color: p.fg2)),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// "4,310": a whole number in [unit] with thousands separators.
String _formatVolume(double kg, String unit) {
  final n = (unit == 'lbs' ? kgToLbs(kg) : kg).round();
  final digits = n.toString();
  final out = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
    out.write(digits[i]);
  }
  return out.toString();
}
