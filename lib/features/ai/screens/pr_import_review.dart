import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/utils/exercise_name.dart';
import '../../../core/utils/weight_converter.dart';
import '../../../shared/models/one_rep_max.dart';
import '../../../shared/widgets/confirm_dialog.dart';
import '../../../shared/widgets/list_group.dart';
import '../../exercises/providers/exercises_provider.dart';
import '../../personal_bests/providers/personal_bests_provider.dart';
import '../../profile/providers/profile_provider.dart';
import '../models/pr_import_result.dart';
import '../providers/ai_import_review_provider.dart';
import '../widgets/pr_edit_sheet.dart';

/// Checks the PRs read from a file before they're saved (#251): every one in
/// the file's order, ticked, and tappable to fix. What the file leaves open is
/// asked once for all of it (kg or lbs, which way round its dates go), and a
/// lift with no date is saved as today unless it's given one.
///
/// Nothing here writes until Save, which stores the ticked ones in one go
/// ([buildPrPayload], `ai_import_accept`).
class PrImportReview extends ConsumerStatefulWidget {
  const PrImportReview({super.key, required this.review, required this.result});

  final AiImportReview review;
  final PrImportResult result;

  @override
  ConsumerState<PrImportReview> createState() => _PrImportReviewState();
}

class _PrImportReviewState extends ConsumerState<PrImportReview> {
  final Map<int, PrEdit> _edits = {};
  final Map<int, bool> _ticks = {};

  /// The lifts whose current max the imported PR replaces, by exercise ID.
  final Set<String> _useImported = {};
  String? _unit;
  bool? _monthFirst;
  DateTime? _undatedAs;
  bool _busy = false;
  String? _error;

  static const _maxWidth = 880.0;

  Future<void> _edit(ReviewedPr pr) async {
    final preference = ref.read(unitPreferenceProvider);
    final edit = await showPrEditSheet(
      context,
      pr: pr,
      edit: _edits[pr.index],
      unit: _unit ?? (preference == 'kg' ? 'kg' : 'lb'),
      today: DateTime.now(),
    );
    if (edit != null && mounted) setState(() => _edits[pr.index] = edit);
  }

  Future<void> _dateAll() async {
    final picked = await pickPrDate(context, today: DateTime.now());
    if (picked != null && mounted) setState(() => _undatedAs = picked);
  }

  Future<void> _save(List<ReviewedPr> prs, List<CurrentMaxChoice> choices) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final payload = buildPrPayload(
      prs,
      asCurrentMax: {
        for (final c in choices)
          if (_useImported.contains(c.exercise.id)) c.pr.index,
      },
    );
    final lifts = {for (final pr in prs.where((p) => p.included)) pr.liftKey}.length;
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final saved = await ref.read(aiImportReviewProvider(widget.review.jobId).notifier).accept(payload);
      if (!mounted) return;
      final count = saved.prCount ?? prs.where((p) => p.included).length;
      messenger?.showSnackBar(
        SnackBar(
          content: Text('Saved ${_prs(count)} across $lifts ${lifts == 1 ? 'lift' : 'lifts'}'),
        ),
      );
      context.go(AppConstants.routePrs);
    } catch (e) {
      debugPrint('[ai_import] saving PRs failed: $e');
      if (mounted) {
        setState(() {
          _busy = false;
          _error = "Couldn't save your PRs. Your review is kept, so try again.";
        });
      }
    }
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

  String _prs(int n) => n == 1 ? '1 PR' : '$n PRs';

  @override
  Widget build(BuildContext context) {
    final appBar = AppBar(title: const Text('Review PRs'));
    final exercises = ref.watch(exercisesProvider);
    final bests = ref.watch(personalBestsProvider);
    // Matching and "already saved" need both. If one can't load, the review
    // still works: the server matches by name and keeps every current max.
    if ((exercises.isLoading && !exercises.hasValue && !exercises.hasError) ||
        (bests.isLoading && !bests.hasValue && !bests.hasError)) {
      return Scaffold(
        appBar: appBar,
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final today = DateTime.now();
    final saved = bests.value ?? const [];
    final prs = reviewPrs(
      widget.result,
      catalog: exercises.value ?? const [],
      saved: saved,
      today: today,
      edits: _edits,
      ticks: _ticks,
      unit: _unit,
      monthFirst: _monthFirst,
      undatedAs: _undatedAs,
    );
    final included = prs.where((p) => p.included).toList();
    final choices = currentMaxChoices(prs, saved: saved, formula: ref.watch(oneRepMaxFormulaProvider), today: today);

    // Asked while a ticked PR depends on the answer, and kept on screen after
    // it's given so it can be changed.
    final asksUnit = included.any((p) => p.source.unit == null && _edits[p.index]?.unit == null);
    final datesToSettle = included.where((p) => p.source.dateOptions != null && _edits[p.index]?.date == null);
    final openQuestions = [asksUnit && _unit == null, datesToSettle.isNotEmpty && _monthFirst == null].where((q) => q).length;
    final undated = included
        .where((p) => p.dateState == PrDateState.missing || (_undatedAs != null && _isDatedTogether(p)))
        .length;

    final sections = <Widget>[
      if (asksUnit) _unitQuestion(),
      if (datesToSettle.isNotEmpty) _dateQuestion(datesToSettle.first.source),
      if (undated > 0) _undatedCard(undated, today),
    ];
    final maxes = _currentMaxes(included, choices);
    final skipped = widget.result.notImported.isEmpty ? null : _notImported();

    return Scaffold(
      appBar: appBar,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final side = math.max(16.0, (constraints.maxWidth - _maxWidth) / 2);
          final wide = constraints.maxWidth - side * 2 >= 640;
          return ListView(
            key: const Key('pr_review_list'),
            padding: EdgeInsets.fromLTRB(side, 16, side, 24),
            children: [
              for (final s in sections) Padding(padding: const EdgeInsets.only(bottom: 16), child: s),
              ListGroup(
                header: _SectionHeader(
                  title: 'What was read',
                  detail:
                      'In the same order as your files. Tap a lift to fix it, or untick one to leave it out.'
                      '${widget.result.handwritten ? ' This was handwritten, so check every weight against your page.' : ''}',
                ),
                children: [
                  for (final pr in prs)
                    _PrRow(
                      key: Key('pr_review_row_${pr.index}'),
                      pr: pr,
                      unit: ref.watch(unitPreferenceProvider),
                      wide: wide,
                      edited: _edits[pr.index],
                      onTick: _busy ? null : (v) => setState(() => _ticks[pr.index] = v),
                      onEdit: _busy ? null : () => _edit(pr),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              if (wide && maxes != null && skipped != null)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: maxes),
                    const SizedBox(width: 16),
                    Expanded(child: skipped),
                  ],
                )
              else ...[
                if (maxes != null) ...[maxes, const SizedBox(height: 16)],
                ?skipped,
              ],
            ],
          );
        },
      ),
      bottomNavigationBar: _bottomBar(prs, included.length, choices, openQuestions),
    );
  }

  /// A PR that took the date set for all the undated ones.
  bool _isDatedTogether(ReviewedPr p) =>
      _edits[p.index]?.date == null &&
      p.source.dateOptions == null &&
      p.dateState == PrDateState.known &&
      p.date != p.source.date;

  Widget _question({required String title, required String detail, required Widget answer}) => ListGroup(
    children: [
      GroupableTile(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Heading(title: title, detail: detail),
            const SizedBox(height: 12),
            answer,
          ],
        ),
      ),
    ],
  );

  Widget _unitQuestion() => _question(
    title: 'Are these in kg or lbs?',
    detail: widget.result.prs.every((p) => p.unit == null)
        ? 'Your file has no unit beside its weights.'
        : 'Some weights in your file have no unit beside them.',
    answer: SegmentedButton<String>(
      key: const Key('pr_review_unit'),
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
  );

  Widget _dateQuestion(ImportedPr example) => _question(
    title: 'Which date is ${example.dateText}?',
    detail: "We'll read every date in the file the same way.",
    answer: SegmentedButton<bool>(
      key: const Key('pr_review_date_order'),
      segments: [
        ButtonSegment(value: true, label: Text(formatDate(example.dateOptions!.mdy))),
        ButtonSegment(value: false, label: Text(formatDate(example.dateOptions!.dmy))),
      ],
      selected: {?_monthFirst},
      emptySelectionAllowed: true,
      showSelectedIcon: false,
      onSelectionChanged: _busy
          ? null
          : (s) {
              if (s.isNotEmpty) setState(() => _monthFirst = s.first);
            },
    ),
  );

  Widget _undatedCard(int count, DateTime today) {
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    final lifts = count == 1 ? '1 lift' : '$count lifts';
    if (_undatedAs case final date?) {
      return ListGroup(
        children: [
          GroupableTile(
            key: const Key('pr_review_dated'),
            padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
            child: Row(
              children: [
                Icon(Icons.check, size: 18, color: tokens.palette.fg2),
                const SizedBox(width: 10),
                Expanded(child: Text('$lifts dated ${formatDate(date)}', style: theme.textTheme.titleSmall)),
                TextButton(
                  key: const Key('pr_review_dated_undo'),
                  onPressed: _busy ? null : () => setState(() => _undatedAs = null),
                  child: const Text('Undo'),
                ),
              ],
            ),
          ),
        ],
      );
    }
    final heading = _Heading(
      title: count == 1 ? '1 lift has no date' : '$lifts have no date',
      detail: count == 1
          ? "We'll use today, ${formatDate(today)}, unless you change it."
          : "We'll use today, ${formatDate(today)}, unless you change them here or one at a time.",
    );
    final button = FilledButton.icon(
      key: const Key('pr_review_date_all'),
      style: tokens.secondaryButtonStyle.copyWith(
        minimumSize: const WidgetStatePropertyAll(Size(0, NomorexSizes.controlHeight)),
      ),
      onPressed: _busy ? null : _dateAll,
      icon: const Icon(Icons.calendar_today_outlined, size: 18),
      label: Text(count == 1 ? 'Set a date' : 'Set a date for all $count'),
    );
    return ListGroup(
      children: [
        GroupableTile(
          key: const Key('pr_review_undated'),
          padding: const EdgeInsets.all(16),
          child: LayoutBuilder(
            builder: (context, constraints) => constraints.maxWidth >= 560
                ? Row(
                    children: [
                      Expanded(child: heading),
                      const SizedBox(width: 16),
                      button,
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [heading, const SizedBox(height: 12), button],
                  ),
          ),
        ),
      ],
    );
  }

  /// What happens to the current maxes, or null when nothing does: every
  /// ticked lift has one already, the same as here.
  Widget? _currentMaxes(List<ReviewedPr> included, List<CurrentMaxChoice> choices) {
    final saved = ref.read(personalBestsProvider).value ?? const [];
    final starting = included.any((p) => !saved.any((e) => e.exerciseId == p.exercise?.id && e.setsCurrentMax));
    if (choices.isEmpty && !starting) return null;
    final tokens = NomorexTokens.of(context);
    final unit = ref.watch(unitPreferenceProvider);
    String label(OneRepMax max) => '${formatShortWeight(max.kg, unit)}${max.isEstimated ? ' (est.)' : ''}';
    return ListGroup(
      key: const Key('pr_review_maxes'),
      header: _SectionHeader(
        title: 'Current maxes',
        detail: starting
            ? 'Lifts without one start from their newest PR here. You can change them any time.'
            : 'Your percentage sets are worked out from these. You can change them any time.',
      ),
      children: [
        for (final c in choices)
          GroupableTile(
            key: Key('pr_review_max_${c.exercise.id}'),
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('${c.exercise.name} already has one', style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 4),
                Text(
                  _useImported.contains(c.exercise.id)
                      ? 'Percentage sets will be worked out from ${label(c.imported)}.'
                      : 'Percentage sets stay worked out from ${label(c.current)}. '
                            'The ${formatShortWeight(c.pr.weightKg!, unit)} PR is saved either way.',
                  style: tokens.bodySmall,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    for (final (i, use) in const [false, true].indexed) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(
                        child: _ChoiceButton(
                          key: Key('pr_review_max_${use ? 'use' : 'keep'}_${c.exercise.id}'),
                          label: use ? 'Use ${label(c.imported)} instead' : 'Keep ${label(c.current)}',
                          selected: _useImported.contains(c.exercise.id) == use,
                          onTap: _busy
                              ? null
                              : () => setState(
                                  () => use ? _useImported.add(c.exercise.id) : _useImported.remove(c.exercise.id),
                                ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _notImported() {
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    return ListGroup(
      key: const Key('pr_review_not_imported'),
      header: const _SectionHeader(title: 'Not imported', detail: "Only weights you've lifted count as PRs."),
      children: [
        for (final item in widget.result.notImported)
          GroupableTile(
            child: Row(
              children: [
                Expanded(child: Text(item.text, style: theme.textTheme.bodyMedium)),
                const SizedBox(width: 12),
                Text(item.reason, style: tokens.bodySmall),
              ],
            ),
          ),
      ],
    );
  }

  Widget _bottomBar(List<ReviewedPr> prs, int count, List<CurrentMaxChoice> choices, int openQuestions) {
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    final palette = tokens.palette;
    final wide = MediaQuery.sizeOf(context).width >= AppConstants.kMobileBreakpoint;
    final hint = switch (openQuestions) {
      0 => count == 0 ? 'Tick at least one PR to save.' : null,
      1 => 'Answer the question above to save.',
      _ => 'Answer the two questions above to save.',
    };
    const height = WidgetStatePropertyAll(Size(0, NomorexSizes.controlHeight));
    final save = FilledButton(
      key: const Key('pr_review_save'),
      style: const ButtonStyle(minimumSize: height),
      onPressed: _busy || hint != null ? null : () => _save(prs, choices),
      child: _busy
          ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
          : Text(count == 0 ? 'Save PRs' : 'Save ${_prs(count)}'),
    );
    return Material(
      color: palette.bg1,
      child: SafeArea(
        top: false,
        child: Container(
          decoration: BoxDecoration(border: Border(top: BorderSide(color: palette.borderSubtle))),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          // heightFactor keeps the bar its own height rather than the screen's.
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: _maxWidth),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (hint != null) ...[
                    Text(hint, key: const Key('pr_review_hint'), style: tokens.bodySmall),
                    const SizedBox(height: 8),
                  ],
                  if (_error case final error?) ...[
                    Text(error, key: const Key('pr_review_error'), style: TextStyle(color: theme.colorScheme.error)),
                    const SizedBox(height: 8),
                  ],
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      FilledButton(
                        key: const Key('pr_review_discard'),
                        style: tokens.secondaryButtonStyle.copyWith(minimumSize: height),
                        onPressed: _busy ? null : _discard,
                        child: const Text('Discard'),
                      ),
                      const SizedBox(width: 12),
                      if (wide) save else Expanded(child: save),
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
}

class _Heading extends StatelessWidget {
  const _Heading({required this.title, required this.detail});

  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Semantics(header: true, child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
      const SizedBox(height: 4),
      Text(detail, style: NomorexTokens.of(context).bodySmall),
    ],
  );
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, required this.detail});

  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
    child: SizedBox(width: double.infinity, child: _Heading(title: title, detail: detail)),
  );
}

/// One of two neutral answers; the chosen one has the strong edge.
class _ChoiceButton extends StatelessWidget {
  const _ChoiceButton({super.key, required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = NomorexTokens.of(context).palette;
    return Semantics(
      selected: selected,
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, NomorexSizes.controlHeight),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          foregroundColor: palette.fg1,
          backgroundColor: selected ? palette.bg3 : Colors.transparent,
          side: BorderSide(color: selected ? palette.fg1 : palette.borderDefault),
        ),
        onPressed: onTap,
        child: Text(label, textAlign: TextAlign.center),
      ),
    );
  }
}

/// One PR: its tick beside the row's own tap target, which opens the edit
/// sheet. What needs a look is in orange.
class _PrRow extends StatelessWidget {
  const _PrRow({
    super.key,
    required this.pr,
    required this.unit,
    required this.wide,
    required this.edited,
    required this.onTick,
    required this.onEdit,
  });

  final ReviewedPr pr;
  final String unit;
  final bool wide;
  final PrEdit? edited;
  final ValueChanged<bool>? onTick;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    final palette = tokens.palette;
    final source = pr.source;
    final off = !pr.included;
    final quiet = tokens.bodySmall.copyWith(color: palette.fg2);
    final check = tokens.bodySmall.copyWith(color: off ? palette.fg3 : palette.primaryText);

    final weight = Text.rich(
      TextSpan(
        style: tokens.weight.copyWith(color: off ? palette.fg3 : (pr.weightKg == null ? palette.primaryText : palette.fg1)),
        children: [
          TextSpan(
            text: switch (pr.weightKg) {
              final kg? => formatWeightForPreference(kg, unit),
              null => '${_number(edited?.weight ?? source.weight)} (kg or lbs?)',
            },
          ),
          TextSpan(
            text: ' × ${pr.reps}',
            style: theme.textTheme.bodyMedium?.copyWith(color: off ? palette.fg3 : palette.fg2),
          ),
        ],
      ),
    );

    // What the file says, when what's shown isn't quite it.
    final fromFile = edited?.date == null && source.dateText != null ? 'file says “${source.dateText}”' : null;
    final renamed =
        edited?.exercise == null &&
        pr.exercise != null &&
        !pr.exercise!.matchKeys.contains(normalizeExerciseName(source.name));
    final unsure = renamed && source.match?.confidence == 'low';
    final aliased =
        edited?.exercise == null && normalizeExerciseName(pr.name) != normalizeExerciseName(source.name);
    final details = Text.rich(
      TextSpan(
        style: quiet,
        children: [
          ...switch (pr.dateState) {
            PrDateState.known => [
              TextSpan(text: formatDate(pr.date!)),
              if (fromFile != null && source.dateApproximate) TextSpan(text: ' · $fromFile', style: check),
            ],
            PrDateState.ambiguous => [TextSpan(text: '${source.dateText} (which date?)', style: check)],
            PrDateState.missing => [
              TextSpan(
                text: fromFile != null
                    ? 'Using today · $fromFile'
                    : pr.alreadySaved && off
                    ? 'No date'
                    : 'No date · using today',
                style: check,
              ),
            ],
          },
          if (pr.alreadySaved) const TextSpan(text: ' · already saved'),
          if (aliased && !unsure) TextSpan(
              text: fromFile != null && source.dateApproximate
                  ? ' and “${source.name}”'
                  : ' · file says “${source.name}”',
            ),
          if (source.note case final note?) TextSpan(text: ' · $note'),
        ],
      ),
    );
    final name = Text(
      pr.name,
      style: theme.textTheme.titleSmall?.copyWith(color: off ? palette.fg3 : palette.fg1),
    );
    final warning = pr.exercise == null
        ? Text('Not in your exercises. Saved as a custom one.', style: check)
        : unsure
        ? Text('Your file says “${source.name}”. Is this the right lift?', style: check)
        : null;

    return GroupableTile(
      padding: EdgeInsets.zero,
      child: Row(
        children: [
          const SizedBox(width: 4),
          Checkbox(
            key: Key('pr_review_tick_${pr.index}'),
            value: pr.included,
            semanticLabel: 'Import ${pr.name}',
            onChanged: onTick == null ? null : (v) => onTick!(v ?? false),
          ),
          Expanded(
            child: MergeSemantics(
              child: Semantics(
                button: true,
                hint: 'Edit',
                child: InkWell(
                  key: Key('pr_review_edit_${pr.index}'),
                  onTap: onEdit,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(4, 12, 16, 12),
                    child: Row(
                      children: [
                        if (wide) ...[
                          Expanded(
                            flex: 5,
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [name, ?warning]),
                          ),
                          const SizedBox(width: 12),
                          Expanded(flex: 4, child: weight),
                          const SizedBox(width: 12),
                          Expanded(flex: 4, child: details),
                        ] else
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [name, const SizedBox(height: 2), weight, const SizedBox(height: 2), details, ?warning],
                            ),
                          ),
                        const SizedBox(width: 12),
                        Icon(Icons.edit_outlined, size: 18, color: palette.fg2),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static String _number(double v) => v == v.roundToDouble() ? '${v.round()}' : '$v';
}
