import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/distance_converter.dart';
import '../../../core/utils/exercise_name.dart';
import '../../../core/utils/percent_range.dart';
import '../../../core/utils/rpe.dart';
import '../../../core/utils/set_time_format.dart';
import '../../../shared/models/set_measure.dart';
import '../../../shared/widgets/confirm_dialog.dart';
import '../../../shared/widgets/list_group.dart';
import '../../exercises/providers/exercises_provider.dart';
import '../../exercises/widgets/exercise_picker.dart';
import '../../profile/providers/profile_provider.dart';
import '../../workouts/utils/set_resolver.dart';
import '../../workouts/utils/set_target.dart';
import '../core/ai_provider.dart';
import '../models/ai_import_result.dart';
import '../providers/ai_import_runs_provider.dart';
import '../providers/ai_import_review_provider.dart';
import '../utils/import_file_cache.dart';
import '../utils/genkit_call.dart';
import '../utils/import_messages.dart';

/// Where "Review" leads for a finished import: a read-only preview of what was
/// read, with the few fixes a save needs (title, exercise matches, the unit of
/// unlabelled weights), then Accept, Discard, or a re-run as the other type.
///
/// Reached from the Home card and the import alert.
class AiImportReviewScreen extends ConsumerWidget {
  const AiImportReviewScreen({super.key, required this.jobId});

  final String jobId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final review = ref.watch(aiImportReviewProvider(jobId));
    return switch (review) {
      AsyncData(value: final r?) when r.status == 'ready' && r.result != null => _ReviewBody(
        key: ValueKey(r.jobId),
        review: r,
        result: r.result!,
      ),
      AsyncData(value: final r?) when r.status == 'accepted' => _Message(
        message: 'This import has already been saved.',
        action: (r.acceptedWorkoutId ?? r.acceptedProgramId) == null
            ? null
            : (
                label: r.acceptedProgramId != null ? 'Open program' : 'Open workout',
                onPressed: () => context.pushReplacement(
                  r.acceptedProgramId != null
                      ? AppConstants.routeProgramDetail(r.acceptedProgramId!)
                      : AppConstants.routeWorkoutDetail(r.acceptedWorkoutId!),
                ),
              ),
      ),
      AsyncData() => const _Message(message: 'This import is no longer available.'),
      AsyncError() => _Message(
        message: "Couldn't load this import. Check your connection and try again.",
        action: (label: 'Try again', onPressed: () => ref.invalidate(aiImportReviewProvider(jobId))),
      ),
      _ => Scaffold(
        appBar: AppBar(title: const Text('Review import')),
        body: const Center(child: CircularProgressIndicator()),
      ),
    };
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.message, this.action});

  final String message;
  final ({String label, VoidCallback onPressed})? action;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Review import')),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(message, key: const Key('ai_import_review_message'), style: Theme.of(context).textTheme.bodyLarge),
            if (action case final a?) ...[
              const SizedBox(height: 16),
              FilledButton(onPressed: a.onPressed, child: Text(a.label)),
            ],
          ],
        ),
      ),
    );
  }
}

class _ReviewBody extends ConsumerStatefulWidget {
  const _ReviewBody({super.key, required this.review, required this.result});

  final AiImportReview review;
  final AiImportResult result;

  @override
  ConsumerState<_ReviewBody> createState() => _ReviewBodyState();
}

class _ReviewBodyState extends ConsumerState<_ReviewBody> {
  late final TextEditingController _title = TextEditingController(text: widget.result.title ?? '');
  late final TextEditingController _description = TextEditingController(text: widget.result.description ?? '');
  late final List<ExerciseToCheck> _toCheck = widget.result.exercisesToCheck;
  late final bool _needsUnit = widget.result.needsUnit;
  final Map<String, ExerciseFix> _fixes = {};

  /// What the lifter changed sets to be measured in, by [ImportSet.key].
  final Map<String, SetMeasureFix> _setFixes = {};
  String? _unit;
  bool _busy = false;
  String? _error;

  AiImportResult get _result => widget.result;
  String get _thing => _result.isProgram ? 'program' : 'workout';
  String get _other => _result.isProgram ? 'workout' : 'program';
  bool get _canAccept => !_busy && (!_needsUnit || _unit != null);

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _accept() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final reviewed = buildReviewedPayload(
        _result.raw,
        title: _title.text,
        description: _description.text,
        fixes: _fixes,
        unit: _unit,
        setFixes: _setFixes,
      );
      final saved = await ref.read(aiImportReviewProvider(widget.review.jobId).notifier).accept(reviewed);
      if (!mounted) return;
      final location = saved.programId != null
          ? AppConstants.routeProgramDetail(saved.programId!)
          : AppConstants.routeWorkoutDetail(saved.workoutId!);
      context.pushReplacement(location);
    } catch (e) {
      debugPrint('[ai_import] accept failed: $e');
      if (mounted) {
        setState(() {
          _busy = false;
          _error = "Couldn't save the $_thing. Your review is kept, so try again.";
        });
      }
    }
  }

  /// Who reads a re-run with the lifter's own key, for the wording.
  String get _rerunProviderName =>
      CloudAiProvider.fromId(widget.review.provider)?.label ?? 'your AI';

  Future<void> _rerun() async {
    final local = widget.review.ranOnDevice;
    final confirmed = await showConfirmDialog(
      context,
      title: 'Extract as a $_other instead?',
      message: local
          ? 'Your files are read again and extracted as a $_other with $_rerunProviderName, using your key. '
                'What was extracted this time is replaced.'
          : 'Your files are read again and extracted as a $_other. This uses one of your imports. '
                'What was extracted this time is replaced.',
      confirmLabel: 'Extract as a $_other',
    );
    if (!confirmed || !mounted) return;
    if (local) return _rerunOnDevice();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(aiImportReviewProvider(widget.review.jobId).notifier).rerunAs(widget.review.importId, _other);
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text("Reading your import again as a $_other. You'll be told when it's ready.")),
      );
      context.go(AppConstants.routeHome);
    } on GenkitFlowException catch (e) {
      final refused = const {'FAILED_PRECONDITION', 'RESOURCE_EXHAUSTED', 'INVALID_ARGUMENT'}.contains(e.status);
      if (mounted) {
        setState(() {
          _busy = false;
          _error = refused ? importRefusalMessage(e.message) : e.message;
        });
      }
    } catch (e) {
      debugPrint('[ai_import] re-run failed: $e');
      if (mounted) {
        setState(() {
          _busy = false;
          _error = "The import couldn't be re-run. Try again in a moment.";
        });
      }
    }
  }

  /// Reads this device's copy of the files again, then shows the import
  /// screen, where the run's row shows its progress.
  Future<void> _rerunOnDevice() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final started = await ref.read(aiImportRunsProvider.notifier).rerunFromCache(widget.review.importId, _other);
    if (!mounted) return;
    if (!started) {
      setState(() {
        _busy = false;
        _error = "This device no longer has the files, so it can't read them again.";
      });
      return;
    }
    context.pushReplacement(AppConstants.routeAiImport);
  }

  Future<void> _discard() async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Discard this import?',
      message: "What was read is deleted and nothing is saved. The import it used isn't given back.",
      confirmLabel: 'Discard',
    );
    if (!confirmed || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(aiImportReviewProvider(widget.review.jobId).notifier).discard();
      if (!mounted) return;
      if (context.canPop()) {
        context.pop();
      } else {
        context.go(AppConstants.routeHome);
      }
    } catch (e) {
      debugPrint('[ai_import] discard failed: $e');
      if (mounted) {
        setState(() {
          _busy = false;
          _error = "Couldn't discard the import. Try again.";
        });
      }
    }
  }

  Future<void> _fix(ExerciseToCheck item) async {
    final fix = await showDialog<ExerciseFix>(
      context: context,
      builder: (_) => _ExerciseFixDialog(item: item),
    );
    if (fix != null && mounted) setState(() => _fixes[item.key] = fix);
  }

  Future<void> _fixSet(ImportSet set) async {
    final fix = await showDialog<SetMeasureFix>(
      context: context,
      builder: (_) => _SetMeasureDialog(
        set: set,
        current: _setFixes[set.key],
        distanceUnit: ref.read(distanceUnitProvider),
      ),
    );
    if (fix != null && mounted) setState(() => _setFixes[set.key] = fix);
  }

  /// The preview's rows, built lazily so a long program stays quick.
  List<WidgetBuilder> _rows() {
    final rows = <WidgetBuilder>[
      (_) => _summary(),
      (_) => _titleField(),
      (_) => _descriptionField(),
      if (_needsUnit) (_) => _unitChoice(),
      if (_toCheck.isNotEmpty) (_) => _exercisesToCheck(),
      if (_result.unstructured.isNotEmpty) (_) => _unstructured(),
    ];
    if (_result.isProgram) {
      for (final (w, week) in _result.weeks.indexed) {
        rows.add((_) => _WeekHeader(label: week.label ?? 'Week ${w + 1}', index: w));
        for (final (d, day) in week.days.indexed) {
          rows.add((_) => _dayGroup(day, 'Day ${d + 1}'));
        }
      }
    } else {
      for (final day in _result.days) {
        rows.add((_) => _dayGroup(day, 'Exercises'));
      }
    }
    return rows;
  }

  /// What the files were read as, and the way to read them as the other
  /// type. One group like the sections under it, so the page reads as one
  /// stack: the type and its counts on the left, the re-run as a real button
  /// with what it costs under it.
  Widget _summary() {
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: tokens.fg3);
    final weeks = _result.weeks.length;
    final training = _result.days.where((d) => d.exercises.isNotEmpty).length;
    final rest = _result.days.where((d) => d.isRestDay).length;
    final exercises = _result.exercises.length;
    final facts = _result.isProgram
        ? [
            '$weeks ${weeks == 1 ? 'week' : 'weeks'}',
            '$training training ${training == 1 ? 'day' : 'days'}',
            if (rest > 0) '$rest rest ${rest == 1 ? 'day' : 'days'}',
          ].join(' · ')
        : '$exercises ${exercises == 1 ? 'exercise' : 'exercises'}';

    final kind = Row(
      children: [
        Icon(
          _result.isProgram ? Icons.checklist_outlined : Icons.fitness_center_outlined,
          size: 20,
          color: tokens.fg2,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _result.isProgram ? 'A program' : 'A workout',
                key: const Key('ai_import_review_summary'),
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 2),
              Text(facts, key: const Key('ai_import_review_facts'), style: muted),
            ],
          ),
        ),
      ],
    );

    // A run with the lifter's own key re-runs from this device's copy of the
    // files, so it's offered only while the device has them.
    final canRerun =
        !widget.review.ranOnDevice || ref.watch(cachedImportProvider(widget.review.importId)).value != null;
    final rerun = OutlinedButton.icon(
      key: const Key('ai_import_review_rerun'),
      onPressed: _busy ? null : _rerun,
      icon: const Icon(Icons.swap_horiz),
      label: Text('Extract as a $_other instead'),
    );
    final cost = Text(
      widget.review.ranOnDevice ? 'Uses your $_rerunProviderName key again' : 'Uses one of your imports',
      style: muted,
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: ListGroup(
        header: const ListGroupHeader(
          title: 'WHAT WAS READ',
          subtitle: 'Check it against your files, then save it.',
        ),
        children: [
          GroupableTile(
            child: LayoutBuilder(
              builder: (context, constraints) {
                if (!canRerun) return kind;
                // Side by side when there's room; a phone stacks the button
                // under the type, full width.
                if (constraints.maxWidth >= 480) {
                  return Row(
                    children: [
                      Expanded(child: kind),
                      const SizedBox(width: 16),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [rerun, const SizedBox(height: 4), cost],
                      ),
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    kind,
                    const SizedBox(height: 12),
                    rerun,
                    const SizedBox(height: 4),
                    Center(child: cost),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _titleField() => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: TextField(
      key: const Key('ai_import_review_title'),
      controller: _title,
      enabled: !_busy,
      maxLength: 200,
      textCapitalization: TextCapitalization.sentences,
      decoration: InputDecoration(
        labelText: 'Title',
        hintText: _result.isProgram ? 'Imported program' : 'Imported workout',
        counterText: '',
      ),
    ),
  );

  /// What the import saves as the program's description, or as the first
  /// paragraph of the workout's notes. Says so when the AI wrote it, since
  /// it wasn't in the file.
  Widget _descriptionField() => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: TextField(
      key: const Key('ai_import_review_description'),
      controller: _description,
      enabled: !_busy,
      minLines: 2,
      maxLines: 6,
      maxLength: 2000,
      textCapitalization: TextCapitalization.sentences,
      decoration: InputDecoration(
        labelText: 'Description',
        alignLabelWithHint: true,
        helperText: _result.descriptionGenerated
            ? "Written by AI from what it read; your file didn't have one. Edit or clear it."
            : null,
        helperMaxLines: 2,
        counterText: '',
      ),
    ),
  );

  Widget _unitChoice() {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: ListGroup(
        header: const ListGroupHeader(title: 'UNITS'),
        children: [
          GroupableTile(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Some weights have no unit printed. Which unit are they in?', style: theme.textTheme.bodyLarge),
                const SizedBox(height: 4),
                Text(
                  'Only applies to those weights. Weights printed with a unit keep it.',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 12),
                SegmentedButton<String>(
                  key: const Key('ai_import_review_unit'),
                  segments: const [
                    ButtonSegment(value: 'kg', label: Text('kg')),
                    ButtonSegment(value: 'lb', label: Text('lbs')),
                  ],
                  selected: {?_unit},
                  emptySelectionAllowed: true,
                  showSelectedIcon: false,
                  onSelectionChanged: _busy
                      ? null
                      : (s) {
                          if (s.isNotEmpty) setState(() => _unit = s.first);
                        },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _exercisesToCheck() => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: ListGroup(
      header: const ListGroupHeader(
        title: 'EXERCISES TO CHECK',
        subtitle: 'A fix applies everywhere the name appears.',
      ),
      children: [
        for (final (i, item) in _toCheck.indexed)
          _FixRow(
            key: Key('ai_import_review_check_$i'),
            buttonKey: Key('ai_import_review_fix_$i'),
            item: item,
            fix: _fixes[item.key],
            onFix: _busy ? null : () => _fix(item),
          ),
      ],
    ),
  );

  Widget _unstructured() {
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: ListGroup(
        header: const ListGroupHeader(
          title: "COULDN'T BE STRUCTURED",
          subtitle: 'Saved as notes, in the original wording, on the week, day or exercise it belongs to.',
        ),
        children: [
          for (final (i, item) in _result.unstructured.indexed)
            GroupableTile(
              key: Key('ai_import_review_unstructured_$i'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (item.location case final location?) Text(location.toUpperCase(), style: tokens.eyebrow),
                  Text(item.originalText, style: theme.textTheme.bodyMedium),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _dayGroup(ImportDay day, String fallback) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final weekday = day.weekday == null ? null : '${day.weekday![0].toUpperCase()}${day.weekday!.substring(1)}';
    final title = [?weekday, ?day.title].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: ListGroup(
        header: ListGroupHeader(title: (title.isEmpty ? fallback : title).toUpperCase()),
        children: [
          if (day.isRestDay)
            GroupableTile(child: Text('Rest day', style: theme.textTheme.bodyLarge))
          else if (day.exercises.isEmpty)
            GroupableTile(child: Text('Nothing was read for this day.', style: muted)),
          if (day.notes case final notes?) GroupableTile(child: Text(notes, style: muted)),
          // A day of several sessions (AM, PM …) shows each one's lifts under
          // its name: each becomes its own workout.
          if (day.sessions.length > 1)
            for (final (i, session) in day.sessions.indexed) ...[
              GroupableTile(
                key: ValueKey('ai_review_session_${title}_$i'),
                child: Semantics(
                  header: true,
                  child: Text(
                    [session.label(i), ?session.notes].join(' · '),
                    style: theme.textTheme.titleSmall,
                  ),
                ),
              ),
              for (final exercise in session.exercises) _ExerciseTile(
                  exercise: exercise,
                  fixes: _fixes,
                  unit: _unit,
                  setFixes: _setFixes,
                  onFixSet: _busy ? null : _fixSet,
                ),
            ]
          else
            for (final exercise in day.exercises) _ExerciseTile(
                  exercise: exercise,
                  fixes: _fixes,
                  unit: _unit,
                  setFixes: _setFixes,
                  onFixSet: _busy ? null : _fixSet,
                ),
        ],
      ),
    );
  }

  Widget _bottomBar() {
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    final palette = tokens.palette;
    return Material(
      color: palette.bg1,
      child: SafeArea(
        top: false,
        child: Container(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: palette.borderSubtle)),
          ),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          // heightFactor keeps the bar its own height rather than the screen's.
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_result.handwritten) ...[
                    Container(
                      key: const Key('ai_import_review_handwritten'),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: palette.primarySubtle,
                        borderRadius: BorderRadius.circular(NomorexSizes.radiusLg),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.edit_note, color: palette.primaryText),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'This was handwritten. Check every weight against your page before training with it: '
                              'smudged numbers can be misread without being flagged.',
                              style: theme.textTheme.bodyMedium,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (_needsUnit && _unit == null) ...[
                    Text(
                      'Choose kg or lbs for the weights with no unit to save.',
                      key: const Key('ai_import_review_unit_hint'),
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 8),
                  ],
                  if (_error case final error?) ...[
                    Text(
                      error,
                      key: const Key('ai_import_review_error'),
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                    const SizedBox(height: 8),
                  ],
                  Row(
                    children: [
                      FilledButton(
                        key: const Key('ai_import_review_discard'),
                        // The theme's buttons are full width, which a Row can't lay out.
                        style: tokens.secondaryButtonStyle.copyWith(
                          minimumSize: const WidgetStatePropertyAll(Size(0, NomorexSizes.controlHeight)),
                        ),
                        onPressed: _busy ? null : _discard,
                        child: const Text('Discard'),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton(
                          key: const Key('ai_import_review_accept'),
                          onPressed: _canAccept ? _accept : null,
                          child: _busy
                              ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                              : Text('Save $_thing'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows();
    return Scaffold(
      appBar: AppBar(title: const Text('Review import')),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final side = math.max(16.0, (constraints.maxWidth - 720) / 2);
          return ListView.builder(
            key: const Key('ai_import_review_list'),
            padding: EdgeInsets.fromLTRB(side, 16, side, 24),
            itemCount: rows.length,
            itemBuilder: (context, i) => rows[i](context),
          );
        },
      ),
      bottomNavigationBar: _bottomBar(),
    );
  }
}

class _WeekHeader extends StatelessWidget {
  const _WeekHeader({required this.label, required this.index});

  final String label;
  final int index;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(top: index == 0 ? 0 : 8, bottom: 8),
    child: Text(label, style: Theme.of(context).textTheme.titleMedium),
  );
}

/// What a name will be saved as, given the model's match and any fix.
({String text, bool warn}) _resolution(String name, ImportMatch? match, ExerciseFix? fix) => switch (fix) {
  UseExistingExercise(:final exercise) => (text: 'Saved as ${exercise.name}', warn: false),
  CreateCustomExercise(:final name) => (text: 'Saved as a new custom exercise, "$name"', warn: false),
  null => switch (match) {
    null => (text: 'Not in your exercises. Saved as a new custom exercise.', warn: true),
    ImportMatch(confidence: 'exact') => (text: '', warn: false),
    ImportMatch(confidence: 'high', :final name) => (text: 'Matched to $name', warn: false),
    ImportMatch(:final name) => (text: 'Best guess: $name. Check it.', warn: true),
  },
};

class _FixRow extends StatelessWidget {
  const _FixRow({super.key, required this.buttonKey, required this.item, required this.fix, required this.onFix});

  final Key buttonKey;
  final ExerciseToCheck item;
  final ExerciseFix? fix;
  final VoidCallback? onFix;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    final status = _resolution(item.name, item.match, fix);
    return GroupableTile(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.occurrences > 1 ? '${item.name} (${item.occurrences} times)' : item.name,
                  style: theme.textTheme.bodyLarge,
                ),
                Text(
                  status.text,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: status.warn ? tokens.palette.primaryText : theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          FilledButton(
            key: buttonKey,
            style: tokens.secondaryButtonStyle.copyWith(
              minimumSize: const WidgetStatePropertyAll(Size(0, NomorexSizes.controlHeight)),
            ),
            onPressed: onFix,
            child: Text(
              fix == null ? 'Fix' : 'Change',
              semanticsLabel: '${fix == null ? 'Fix' : 'Change'} ${item.name}',
            ),
          ),
        ],
      ),
    );
  }
}

class _ExerciseTile extends ConsumerWidget {
  const _ExerciseTile({
    required this.exercise,
    required this.fixes,
    required this.unit,
    this.setFixes = const {},
    this.onFixSet,
  });

  final ImportExercise exercise;
  final Map<String, ExerciseFix> fixes;
  final String? unit;
  final Map<String, SetMeasureFix> setFixes;
  final void Function(ImportSet set)? onFixSet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final distanceUnit = ref.watch(distanceUnitProvider);
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final status = _resolution(exercise.name, exercise.match, fixes[normalizeExerciseName(exercise.name)]);
    return GroupableTile(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(exercise.name, style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
          if (status.text.isNotEmpty)
            Text(status.text, style: muted?.copyWith(color: status.warn ? tokens.palette.primaryText : null)),
          if (exercise.sets.isEmpty) Text('No sets were read.', style: muted),
          for (final set in exercise.sets) ...[
            const SizedBox(height: 4),
            _SetLine(
              set: set,
              fixes: fixes,
              unit: unit,
              distanceUnit: distanceUnit,
              fix: setFixes[set.key],
              onFix: onFixSet == null ? null : () => onFixSet!(set),
            ),
          ],
          if (exercise.notes case final notes?) ...[const SizedBox(height: 4), Text(notes, style: muted)],
        ],
      ),
    );
  }
}

class _SetLine extends StatelessWidget {
  const _SetLine({
    required this.set,
    required this.fixes,
    required this.unit,
    this.distanceUnit = DistanceUnit.metric,
    this.fix,
    this.onFix,
  });

  final ImportSet set;
  final Map<String, ExerciseFix> fixes;
  final String? unit;
  final DistanceUnit distanceUnit;

  /// What the lifter changed the measure to, shown instead of what was read.
  final SetMeasureFix? fix;
  final VoidCallback? onFix;

  static const _empty = '—';

  String _num(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final fix = this.fix;
    final unread = {
      for (final u in set.unreadable)
        if (fix == null || (u != 'reps' && u != 'amount')) u,
    };
    final measure = fix?.measure ?? set.measure;
    final score = fix != null ? fix.score : set.score;
    final hasLoad = set.percent != null || set.weight != null;
    final noLoad = !hasLoad && (fix != null ? fix.noLoad : set.noLoad);

    final String? perSet;
    if (fix != null) {
      perSet = measure.isReps
          ? '${fix.amount.round()}'
          : formatMeasureAmount(measure, fix.amount, null, fix.distanceUnit ?? distanceUnit);
    } else if (!measure.isReps) {
      // A distance reads in the system it was printed in: "1 mi", not "1.61 km".
      perSet = set.amount == null
          ? (unread.contains('amount') ? _empty : null)
          : formatMeasureAmount(measure, set.amount!, set.amountMax, set.distanceUnit ?? distanceUnit);
    } else {
      perSet = set.reps == null
          ? (unread.contains('reps') ? _empty : null)
          : set.repsMax == null
          ? '${set.reps}'
          : '${set.reps}–${set.repsMax}';
    }
    final count = unread.contains('sets') ? _empty : '${set.sets}';
    final volume = perSet == null ? '$count ${set.sets == 1 ? 'set' : 'sets'}' : '$count × $perSet';

    final spans = <InlineSpan>[TextSpan(text: volume)];
    if (set.percent != null) {
      spans.add(TextSpan(text: ' @ ${formatPercentTarget(set.percent, set.percentMax)}'));
      if (set.basisName case final basis?) {
        final fix = fixes[normalizeExerciseName(basis)];
        final shown = switch (fix) {
          UseExistingExercise(:final exercise) => exercise.name,
          CreateCustomExercise(:final name) => name,
          null => set.basisMatch?.name ?? basis,
        };
        spans.add(TextSpan(text: ' of $shown'));
      }
    } else if (set.weight != null) {
      final shownUnit = switch (set.unit ?? unit) {
        'kg' => ' kg',
        'lb' => ' lbs',
        _ => ' (unit?)',
      };
      spans
        ..add(const TextSpan(text: ' @ '))
        ..add(TextSpan(text: '${_num(set.weight!)}$shownUnit', style: tokens.weight));
    } else if (noLoad) {
      spans.add(const TextSpan(text: ' · no load'));
    } else if (set.openLoad) {
      spans.add(const TextSpan(text: ' · $kOpenLoadLabel'));
    } else if (unread.contains('load')) {
      spans.add(const TextSpan(text: ' @ $_empty'));
    }
    if (score != null && score != measure) spans.add(TextSpan(text: ' · ${score.scoreLabel}'));
    if (formatRpeTarget(set.rpeMin, set.rpeMax) case final rpe?) {
      spans.add(TextSpan(text: ' · $rpe'));
    } else if (unread.contains('rpe')) {
      spans.add(const TextSpan(text: ' · RPE $_empty'));
    }

    final line = Text.rich(TextSpan(children: spans), style: theme.textTheme.bodyMedium);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (onFix == null)
          line
        else
          Row(
            children: [
              Expanded(child: line),
              // Its own button beside the line, not inside a tile, so it can
              // be announced and activated on its own.
              IconButton(
                key: ValueKey('import_fix_set_${set.key}'),
                tooltip: 'Fix what this set is measured in',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.edit_outlined, size: 18),
                onPressed: onFix,
              ),
            ],
          ),
        if (fix != null) Text('Changed by you', style: muted?.copyWith(color: tokens.palette.primaryText)),
        if (unread.isNotEmpty)
          Text(
            "Couldn't read: ${unread.join(', ')}",
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error),
          ),
        if (set.note case final note?) Text(note, style: muted),
      ],
    );
  }
}

/// Fixes one exercise name: pick one from the catalog, or save it as a new
/// custom exercise (the default for a combination lift like "2 Hang Clean +
/// 1 Jerk", which no catalog entry matches).
class _ExerciseFixDialog extends ConsumerStatefulWidget {
  const _ExerciseFixDialog({required this.item});

  final ExerciseToCheck item;

  @override
  ConsumerState<_ExerciseFixDialog> createState() => _ExerciseFixDialogState();
}

class _ExerciseFixDialogState extends ConsumerState<_ExerciseFixDialog> {
  late final TextEditingController _custom = TextEditingController(text: widget.item.name);

  @override
  void dispose() {
    _custom.dispose();
    super.dispose();
  }

  void _createCustom() {
    final name = _custom.text.trim();
    if (name.isNotEmpty) Navigator.pop(context, CreateCustomExercise(name));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final exercises = ref.watch(exercisesProvider).value ?? const [];
    return AlertDialog(
      title: Text('Fix "${widget.item.name}"'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Use one of your exercises', style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              ExercisePicker(
                key: const Key('ai_import_fix_picker'),
                exercises: exercises,
                selected: null,
                onSelected: (e) => Navigator.pop(context, UseExistingExercise(e)),
                onAddCustom: (name) async => Navigator.pop(context, CreateCustomExercise(name)),
              ),
              const SizedBox(height: 24),
              Text('Or save it as a new custom exercise', style: theme.textTheme.titleSmall),
              const SizedBox(height: 4),
              Text(
                "A custom exercise isn't linked to any other lift's PRs.",
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 8),
              TextField(
                key: const Key('ai_import_fix_custom_name'),
                controller: _custom,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Custom exercise name'),
                onSubmitted: (_) => _createCustom(),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton(
                  key: const Key('ai_import_fix_custom'),
                  onPressed: _createCustom,
                  child: const Text('Save as custom'),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel'))],
    );
  }
}

/// Fixes what one set is measured in: reps, or an amount of time, distance
/// or calories, with its score, and for a set with no load read, whether it
/// takes none at all. Pops a [SetMeasureFix], or null when cancelled.
class _SetMeasureDialog extends StatefulWidget {
  const _SetMeasureDialog({required this.set, required this.distanceUnit, this.current});

  final ImportSet set;
  final SetMeasureFix? current;
  final DistanceUnit distanceUnit;

  @override
  State<_SetMeasureDialog> createState() => _SetMeasureDialogState();
}

class _SetMeasureDialogState extends State<_SetMeasureDialog> {
  late SetMeasure _measure = widget.current?.measure ?? widget.set.measure;
  late SetMeasure? _score = widget.current != null ? widget.current!.score : widget.set.score;
  late bool _noLoad = widget.current?.noLoad ?? widget.set.noLoad;
  late DistanceInputUnit _distanceInput = _startingDistanceInput();
  late final _amount = TextEditingController(text: _initialText());

  bool get _hasLoad => widget.set.percent != null || widget.set.weight != null;

  /// The unit a distance is typed in: the one it was fixed or printed in
  /// ("1 mi" opens in miles), else the lifter's, scaled to the distance.
  DistanceInputUnit _startingDistanceInput() {
    final current = widget.current;
    final system = current?.distanceUnit ?? widget.set.distanceUnit ?? widget.distanceUnit;
    final isDistance = (current?.measure ?? widget.set.measure) == SetMeasure.distance;
    final meters = isDistance ? (current?.amount ?? widget.set.amount) : null;
    return distanceInputUnitFor(meters ?? 0, system);
  }

  String _initialText() {
    final current = widget.current;
    final value = current?.amount ??
        (widget.set.measure.isReps ? widget.set.reps?.toDouble() : widget.set.amount);
    if (value == null) return '';
    return _textFor(current?.measure ?? widget.set.measure, value);
  }

  String _textFor(SetMeasure measure, double value) => switch (measure) {
    SetMeasure.time => formatSetTime(value),
    SetMeasure.distance => _trim(metersToInput(value, _distanceInput)),
    _ => _trim(value),
  };

  static String _trim(double v) => v == v.roundToDouble() ? '${v.round()}' : '$v';

  double? _meters(String text) {
    final n = double.tryParse(text);
    return n == null ? null : metersFromInput(n, _distanceInput);
  }

  /// What's typed, in reps, seconds, meters or calories; null when it isn't
  /// a value the database would take.
  double? get _value {
    final text = _amount.text.trim();
    final double? v = switch (_measure) {
      SetMeasure.time => parseSetTime(text),
      SetMeasure.distance => _meters(text),
      _ => double.tryParse(text),
    };
    if (v == null) return null;
    return switch (_measure) {
      SetMeasure.reps => v >= 1 && v <= 1000 && v == v.roundToDouble() ? v : null,
      SetMeasure.time => v >= 1 && v <= 86400 ? v : null,
      SetMeasure.distance => v > 0 && v <= 1000000 ? v : null,
      SetMeasure.calories => v >= 1 && v <= 10000 ? v : null,
    };
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _setMeasure(SetMeasure m) => setState(() {
    _measure = m;
    if (_score == m) _score = null;
    _amount.clear();
  });

  @override
  Widget build(BuildContext context) {
    final value = _value;
    final label = switch (_measure) {
      SetMeasure.reps => 'Reps',
      SetMeasure.time => 'Time (m:ss)',
      SetMeasure.distance => 'Distance (${_distanceInput.symbol})',
      SetMeasure.calories => 'Calories',
    };
    return AlertDialog(
      title: const Text('Each set is measured in'),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SegmentedButton<SetMeasure>(
                showSelectedIcon: false,
                segments: [
                  for (final m in SetMeasure.values)
                    ButtonSegment(
                      value: m,
                      label: Text(m == SetMeasure.calories ? 'Cal' : m.label, key: Key('import_fix_measure_${m.dbValue}')),
                    ),
                ],
                selected: {_measure},
                onSelectionChanged: (v) => _setMeasure(v.single),
              ),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('import_fix_amount'),
                      controller: _amount,
                      autofocus: true,
                      keyboardType: _measure == SetMeasure.time
                          ? TextInputType.datetime
                          : const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: label,
                        errorText: _amount.text.trim().isNotEmpty && value == null ? 'Not a value a set can have' : null,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  if (_measure == SetMeasure.distance) ...[
                    const SizedBox(width: 12),
                    DropdownButton<DistanceInputUnit>(
                      key: const Key('import_fix_distance_unit'),
                      value: _distanceInput,
                      items: [
                        for (final u in DistanceInputUnit.values) DropdownMenuItem(value: u, child: Text(u.symbol)),
                      ],
                      onChanged: (u) => setState(() => _distanceInput = u ?? _distanceInput),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<SetMeasure?>(
                key: ValueKey('import_fix_score_${_measure.dbValue}'),
                initialValue: _score,
                decoration: const InputDecoration(labelText: 'Score'),
                items: [
                  const DropdownMenuItem<SetMeasure?>(value: null, child: Text('None')),
                  for (final m in SetMeasure.values)
                    if (m != _measure) DropdownMenuItem<SetMeasure?>(value: m, child: Text(m.scoreLabel)),
                ],
                onChanged: (m) => setState(() => _score = m),
              ),
              if (!_hasLoad)
                SwitchListTile(
                  key: const Key('import_fix_no_load'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Takes no load'),
                  subtitle: const Text('An erg, a run or a plank. Off, the lifter chooses a load on the day.'),
                  value: _noLoad,
                  onChanged: (v) => setState(() => _noLoad = v),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          key: const Key('import_fix_save'),
          onPressed: value == null
              ? null
              : () => Navigator.pop(
                  context,
                  SetMeasureFix(
                    measure: _measure,
                    amount: value,
                    score: _score,
                    noLoad: !_hasLoad && _noLoad,
                    distanceUnit: _measure == SetMeasure.distance ? _distanceInput.system : null,
                  ),
                ),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
