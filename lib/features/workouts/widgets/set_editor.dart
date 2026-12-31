import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../utils/set_target.dart';
import '../../profile/providers/profile_provider.dart';
import '../../../core/utils/distance_converter.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/percent_range.dart';
import '../../../core/utils/rep_range.dart';
import '../../../core/utils/rpe.dart';
import '../../../core/utils/weight_converter.dart';
import '../../../core/utils/set_time_format.dart';
import '../../../shared/models/editable_set_row.dart';
import '../../../shared/models/set_measure.dart';
import '../../../shared/models/set_type.dart';
import '../../../shared/widgets/action_sheet.dart';
import '../../../shared/widgets/confirm_dialog.dart';
import '../../../shared/widgets/set_pr_link.dart';
import '../../../shared/widgets/set_type_header.dart';
import '../../../shared/widgets/number_stepper_field.dart';
import '../../../shared/widgets/responsive_layout.dart';
import '../../../shared/widgets/unit_toggle.dart';
import '../../../shared/models/one_rep_max.dart';
import '../../exercises/models/exercise.dart';
import '../../exercises/models/exercise_defaults.dart';
import '../../exercises/providers/exercises_provider.dart';
import '../providers/one_rep_max_provider.dart';
import '../utils/parsed_set.dart';
import '../utils/set_resolver.dart';
import 'effort_question.dart';

/// Turns [SetEditor] into a log of what was done rather than a plan (#268).
/// The sheet asks for results: no ranges, no "On the day", no target RPE, no
/// score, and an optional effort answer for the batch's last set, which this
/// keeps outside the prescription.
class SetEditorLogging {
  const SetEditorLogging({required this.effortOf, required this.onReplaceGroup});

  /// The RPE answered for a set, or null.
  final double? Function(String setId) effortOf;

  /// As [SetEditor.onReplaceGroup], with the effort of the new last set.
  final Future<void> Function(List<String> setIds, int count, Map<String, Object?> prescription, double? effort)
      onReplaceGroup;
}

/// Editable list of sets for a single exercise, plus add controls. Works
/// against [EditableSetRow] rather than a concrete `WorkoutSet`/`ProgramSet`
/// so it's shared between editing a workout and authoring a program.
///
/// Sets are shown the way a coach writes them: one row per run of identical
/// consecutive sets ("3 × 3 · 60% of 1RM"), under a WARM-UP / WORKING /
/// COOL-DOWN header per run of one type (none when every set is working).
/// Tapping a row reopens the sets sheet filled in and saves the whole group
/// through [onReplaceGroup]; its ⋯ menu edits just the last set, changes the
/// type, moves the group, or removes it (asking first when it's more than one
/// set). Groups drag to reorder within their type. Every save that fails shows
/// a snackbar rather than failing silently.
class SetEditor extends ConsumerStatefulWidget {
  const SetEditor({
    super.key,
    required this.sets,
    required this.unit,
    this.exerciseDistanceUnit,
    required this.currentExerciseId,
    required this.currentExerciseName,
    required this.onAddPercentageSets,
    required this.onAddAbsoluteSets,
    required this.onReplaceGroup,
    required this.onReorderSets,
    this.logging,
    this.openAddSets = false,
    this.onAddSetsOpened,
  });

  /// Set when these sets were already done.
  final SetEditorLogging? logging;

  /// Opens the Add sets sheet by itself, for an exercise just picked;
  /// [onAddSetsOpened] says it did, so the owner can turn this off.
  final bool openAddSets;
  final VoidCallback? onAddSetsOpened;

  final List<EditableSetRow> sets;
  /// The user's unit preference ('kg', 'lbs', or 'both').
  final String unit;

  /// The exercise these sets belong to — the basis a percentage set resolves
  /// against when the "Based on" dropdown is left on "This exercise".
  /// The distance unit the exercise pins (an erg), or null to show distances
  /// in the lifter's own.
  final DistanceUnit? exerciseDistanceUnit;
  final String currentExerciseId;
  final String currentExerciseName;
  final Future<void> Function(List<ParsedSet>) onAddPercentageSets;
  final Future<void> Function(AbsoluteSetBatch batch) onAddAbsoluteSets;

  /// Replaces [setIds] (one group, consecutive, of this exercise) with [count]
  /// sets of [prescription] in the same place; a count of 0 removes them.
  /// [prescription] uses the column names (`target_reps`, `weight_mode`,
  /// `absolute_weight_kg` in kg, `set_type`, …), as `replace_workout_set_group`
  /// and `replace_program_set_group` take it.
  final Future<void> Function(List<String> setIds, int count, Map<String, Object?> prescription) onReplaceGroup;
  final Future<void> Function(List<String> orderedSetIds) onReorderSets;

  @override
  ConsumerState<SetEditor> createState() => _SetEditorState();
}

/// Runs of identical consecutive sets. Every prescription column counts, the
/// note and set type included: the editor rewrites a group as copies of its
/// first set, so anything that differs must start a new group.
List<List<EditableSetRow>> groupEditableSets(List<EditableSetRow> sets) {
  bool same(EditableSetRow a, EditableSetRow b) =>
      a.weightMode == b.weightMode &&
      a.targetReps == b.targetReps &&
      a.targetRepsMax == b.targetRepsMax &&
      a.measure == b.measure &&
      a.targetAmount == b.targetAmount &&
      a.targetAmountMax == b.targetAmountMax &&
      a.scoreMeasure == b.scoreMeasure &&
      a.distanceUnit == b.distanceUnit &&
      a.percentage == b.percentage &&
      a.percentageMax == b.percentageMax &&
      a.absoluteWeightKg == b.absoluteWeightKg &&
      a.rpeMin == b.rpeMin &&
      a.rpeMax == b.rpeMax &&
      a.basisExerciseId == b.basisExerciseId &&
      a.note == b.note &&
      a.setType == b.setType;
  final groups = <List<EditableSetRow>>[];
  for (final set in sets) {
    if (groups.isNotEmpty && same(groups.last.last, set)) {
      groups.last.add(set);
    } else {
      groups.add([set]);
    }
  }
  return groups;
}

/// A set's prescription as the group RPCs take it, optionally with a
/// different [type].
Map<String, Object?> _prescriptionOf(EditableSetRow s, {SetType? type}) => {
      'target_reps': s.targetReps,
      'target_reps_max': s.targetRepsMax,
      'weight_mode': s.weightMode,
      'percentage': s.percentage,
      'percentage_max': s.percentageMax,
      'absolute_weight_kg': s.absoluteWeightKg,
      'rpe_min': s.rpeMin,
      'rpe_max': s.rpeMax,
      'basis_exercise_id': s.basisExerciseId,
      'note': s.note,
      'set_type': (type ?? s.setType).dbValue,
      'measure': s.measure.dbValue,
      'target_amount': s.targetAmount,
      'target_amount_max': s.targetAmountMax,
      'score_measure': s.scoreMeasure?.dbValue,
      'distance_unit': s.measure == SetMeasure.distance ? s.distanceUnit?.dbValue : null,
    };

/// What a group's sets ask for before their load: "3", "500 m", "15 cal".
/// A distance reads in the unit it was written in, else in [distanceUnit].
String _groupTarget(List<EditableSetRow> group, DistanceUnit distanceUnit) {
  final s = group.first;
  if (s.measure.isReps) return _repsText(s.targetReps ?? 1, s.targetRepsMax);
  return setTarget(
    measure: s.measure,
    targetAmount: s.targetAmount,
    targetAmountMax: s.targetAmountMax,
    distanceUnit: s.distanceUnit ?? distanceUnit,
  );
}

/// "3 × 3", or "3 × 500 m": the group's count by what each set asks for.
String _groupLabel(List<EditableSetRow> group, DistanceUnit distanceUnit) =>
    '${group.length} × ${_groupTarget(group, distanceUnit)}';

/// How a group is named to screen readers and in its menu: "3 warm-up sets
/// of 3 reps", "1 set of 5 reps", "4 sets of 500 m".
String _groupName(List<EditableSetRow> group, DistanceUnit distanceUnit) {
  final first = group.first;
  final type = first.setType.isWorking ? '' : '${first.setType.label.toLowerCase()} ';
  final sets = group.length == 1 ? 'set' : 'sets';
  final of = first.measure.isReps
      ? formatTargetReps(first.targetReps, first.targetRepsMax)
      : _groupTarget(group, distanceUnit);
  return '${group.length} $type$sets of $of';
}

class _SetEditorState extends ConsumerState<SetEditor> {
  /// The unit this exercise's distances show in: its own, else the lifter's.
  DistanceUnit get _distanceUnit => distanceUnitFor(widget.exerciseDistanceUnit, ref.read(distanceUnitProvider));

  /// The groups' first-set ids in a just-moved order, shown until the save
  /// comes back so the list doesn't snap back meanwhile.
  List<String>? _pendingOrder;

  @override
  void initState() {
    super.initState();
    _openAddSetsIfAsked();
  }

  @override
  void didUpdateWidget(SetEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.openAddSets) _openAddSetsIfAsked();
  }

  void _openAddSetsIfAsked() {
    if (!widget.openAddSets) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.openAddSets) return;
      widget.onAddSetsOpened?.call();
      _add(_catalogRow(ref.read(exercisesProvider).asData?.value));
    });
  }

  /// The exercise's catalog row, for the measure and load a new batch starts
  /// from.
  Exercise? _catalogRow(List<Exercise>? exercises) =>
      exercises?.firstWhereOrNull((e) => e.id == widget.currentExerciseId);

  /// Every rewrite of a group goes through here, so that while logging the
  /// effort of its last set goes with it.
  Future<void> _replace(List<String> ids, int count, Map<String, Object?> prescription, double? effort) =>
      widget.logging?.onReplaceGroup(ids, count, prescription, effort) ??
      widget.onReplaceGroup(ids, count, prescription);

  double? _effortOf(List<EditableSetRow> group) => widget.logging?.effortOf(group.last.id);

  void _failed() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Couldn't save the sets. Try again.")));
  }

  Future<void> _run(Future<void> Function() save) async {
    try {
      await save();
    } catch (_) {
      _failed();
    }
  }

  /// The flat set-id order with [group] moved to the end of [type]'s run
  /// (warm-ups, then working sets, then cool-downs), or null when it's
  /// already there. Within a type, the lifter's order is kept.
  List<String>? _orderForType(List<List<EditableSetRow>> all, List<EditableSetRow> group, SetType type) {
    final others = [...all]..remove(group);
    final at = others.lastIndexWhere((g) => g.first.setType.index <= type.index) + 1;
    final moved = [...others]..insert(at, group);
    final order = [for (final g in moved) ...g.map((s) => s.id)];
    final now = [for (final g in all) ...g.map((s) => s.id)];
    return const ListEquality<String>().equals(order, now) ? null : order;
  }

  /// Saves [ids] as [count] sets of [prescription]. When the type changes,
  /// the group first moves to its new type's run, then is rewritten in place.
  Future<void> _save(
    List<List<EditableSetRow>> all,
    List<EditableSetRow> group,
    List<String> ids,
    int count,
    Map<String, Object?> prescription,
    double? effort,
  ) async {
    final type = SetType.fromDb(prescription['set_type']);
    if (type != group.first.setType) {
      final order = _orderForType(all, group, type);
      if (order != null) await widget.onReorderSets(order);
    }
    await _replace(ids, count, prescription, effort);
  }

  Future<void> _edit(List<List<EditableSetRow>> all, List<EditableSetRow> group, {bool lastOnly = false}) async {
    final first = group.first;
    final ids = lastOnly ? [group.last.id] : [for (final s in group) s.id];
    // Editing one set of a group can only change that set, so it's rewritten
    // where it is rather than moved to another type's run.
    final initial = SetsSheetInitial.fromRow(first, sets: lastOnly ? 1 : group.length, lockCount: lastOnly);
    // Failures surface inside the sheet (it stays open with what was
    // entered), so these saves aren't wrapped in _run.
    Future<void> save(int count, Map<String, Object?> rx, double? effort) =>
        lastOnly ? _replace(ids, count, rx, effort) : _save(all, group, ids, count, rx, effort);
    await showSetsSheet(
      context,
      exercises: ref.read(exercisesProvider).asData?.value ?? const <Exercise>[],
      currentExerciseId: widget.currentExerciseId,
      currentExerciseName: widget.currentExerciseName,
      unit: widget.unit,
      distanceUnit: _distanceUnit,
      initial: initial,
      logging: widget.logging != null,
      lastSetRpe: _effortOf(group),
      onAddPercentage: (sets) =>
          save(sets.length, sets.first.prescription(note: first.note), sets.last.lastSetRpe),
      onAddAbsolute: (batch) => save(batch.sets, batch.prescription(note: first.note), batch.lastSetRpe),
    );
  }

  /// Opens the sheet for a new batch, starting from the last group, or with
  /// none from [exercise]'s defaults ([exerciseSheetDefaults]).
  Future<void> _add(Exercise? exercise) async {
    final prefill = addSheetPrefill(
      widget.sets,
      exercise: exercise,
      // What was done is a weight, not a percentage, so a log starts there.
      hasOneRepMax: widget.logging == null &&
          widget.sets.isEmpty && await hasOneRepMaxFor(ref, widget.currentExerciseId, widget.currentExerciseName),
    );
    if (!mounted) return;
    await showSetsSheet(
      context,
      exercises: ref.read(exercisesProvider).asData?.value ?? const <Exercise>[],
      currentExerciseId: widget.currentExerciseId,
      currentExerciseName: widget.currentExerciseName,
      unit: widget.unit,
      distanceUnit: _distanceUnit,
      prefill: prefill,
      onAddPercentage: widget.onAddPercentageSets,
      onAddAbsolute: widget.onAddAbsoluteSets,
      logging: widget.logging != null,
      defaults: exercise?.defaults,
      onRememberDefaults: widget.logging != null ? null : rememberDefaultsFor(ref, exercise),
    );
  }

  Future<void> _remove(List<List<EditableSetRow>> all, List<EditableSetRow> group) async {
    if (group.length > 1) {
      final confirmed = await showConfirmDialog(
        context,
        title: 'Remove ${group.length} sets?',
        message: '${_groupLabel(group, _distanceUnit)} of ${widget.currentExerciseName} will be removed.',
        confirmLabel: 'Remove',
      );
      if (!confirmed || !mounted) return;
    }
    // Where the group sat, as a flat set index, so Undo can put it back.
    final at = [for (final g in all.takeWhile((g) => g != group)) ...g].length;
    final effort = _effortOf(group);
    try {
      await _replace([for (final s in group) s.id], 0, const {}, null);
    } catch (_) {
      _failed();
      return;
    }
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(
      key: const Key('set_editor_removed'),
      content: Text('Removed ${_groupLabel(group, _distanceUnit)}'),
      // An action keeps a snackbar up until dismissed unless persist is off.
      persist: false,
      action: SnackBarAction(label: 'Undo', onPressed: () => _run(() => _restore(group, at, effort))),
    ));
  }

  /// Puts a removed group back exactly: re-adds its sets, moves them to where
  /// the group was, and rewrites them with its full prescription (note
  /// included, which adding can't carry).
  Future<void> _restore(List<EditableSetRow> group, int at, double? effort) async {
    final first = group.first;
    final before = {for (final s in widget.sets) s.id};
    final target = SetsSheetInitial.fromRow(first, sets: group.length).target;
    if (first.weightMode == 'percentage') {
      await widget.onAddPercentageSets([
        for (final _ in group)
          ParsedSet(
            first.targetReps ?? 1,
            first.percentage ?? 0,
            basisExerciseId: first.basisExerciseId,
            targetRepsMax: first.targetRepsMax,
            percentageMax: first.percentageMax,
            rpeMin: first.rpeMin,
            rpeMax: first.rpeMax,
            setType: first.setType,
            target: target,
            lastSetRpe: effort,
          ),
      ]);
    } else {
      await widget.onAddAbsoluteSets(AbsoluteSetBatch(
        sets: group.length,
        reps: first.targetReps ?? 1,
        repsMax: first.targetRepsMax,
        weightKg: first.weightMode == 'absolute' ? first.absoluteWeightKg : null,
        noLoad: first.weightMode == 'none',
        rpeMin: first.rpeMin,
        rpeMax: first.rpeMax,
        setType: first.setType,
        target: target,
        lastSetRpe: effort,
      ));
    }
    // The re-added rows arrive with the next build.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    final added = [for (final s in widget.sets) if (!before.contains(s.id)) s.id];
    if (added.length != group.length) return;
    final rest = [for (final s in widget.sets) if (!added.contains(s.id)) s.id];
    final order = [...rest]..insertAll(at.clamp(0, rest.length), added);
    if (!const ListEquality<String>().equals(order, [for (final s in widget.sets) s.id])) {
      await widget.onReorderSets(order);
    }
    if (first.note != null) await _replace(added, group.length, _prescriptionOf(first), effort);
  }

  Future<void> _reorder(List<List<EditableSetRow>> all, List<EditableSetRow> moved, int to) async {
    final order = [...all]..remove(moved);
    order.insert(to, moved);
    setState(() => _pendingOrder = [for (final g in order) g.first.id]);
    try {
      await widget.onReorderSets([for (final g in order) ...g.map((s) => s.id)]);
    } catch (_) {
      _failed();
    } finally {
      if (mounted) setState(() => _pendingOrder = null);
    }
  }

  Future<void> _showActions(
    List<List<EditableSetRow>> all,
    List<EditableSetRow> group, {
    required int? moveUpTo,
    required int? moveDownTo,
  }) async {
    final first = group.first;
    final otherTypes = [for (final type in SetType.values) if (type != first.setType) type];
    final action = await showActionSheet<String>(
      context,
      title: '${_groupLabel(group, _distanceUnit)} · ${widget.currentExerciseName}',
      actions: [
        SheetAction('edit', group.length == 1 ? 'Edit set' : 'Edit ${group.length} sets', Icons.edit_outlined),
        if (group.length > 1) const SheetAction('last', 'Edit the last set only', Icons.vertical_align_bottom),
        for (final (i, type) in otherTypes.indexed)
          SheetAction('type:${type.dbValue}', 'Mark as ${type.label.toLowerCase()} set', Icons.label_outline,
              dividerBefore: i == 0),
        if (moveUpTo != null) const SheetAction('up', 'Move up', Icons.arrow_upward, dividerBefore: true),
        if (moveDownTo != null)
          SheetAction('down', 'Move down', Icons.arrow_downward, dividerBefore: moveUpTo == null),
        SheetAction(
          'remove',
          group.length == 1 ? 'Remove set' : 'Remove ${group.length} sets',
          Icons.delete_outline,
          danger: true,
          dividerBefore: true,
        ),
      ],
    );
    if (!mounted || action == null) return;
    if (action.startsWith('type:')) {
      final type = SetType.fromDb(action.substring(5));
      await _run(() => _save(all, group, [for (final s in group) s.id], group.length,
          _prescriptionOf(first, type: type), _effortOf(group)));
      return;
    }
    switch (action) {
      case 'edit':
        await _edit(all, group);
      case 'last':
        await _edit(all, group, lastOnly: true);
      case 'up':
        await _reorder(all, group, moveUpTo!);
      case 'down':
        await _reorder(all, group, moveDownTo!);
      case 'remove':
        await _remove(all, group);
    }
  }

  @override
  Widget build(BuildContext context) {
    final exercises = ref.watch(exercisesProvider).asData?.value ?? const <Exercise>[];
    final thisExercise = _catalogRow(exercises);
    final byId = ref.watch(oneRepMaxProvider).asData?.value ?? const <String, OneRepMax>{};
    final byName = ref.watch(oneRepMaxByNameProvider).asData?.value ?? const <String, OneRepMax>{};
    final tokens = NomorexTokens.of(context);

    var groups = groupEditableSets(widget.sets);
    final pending = _pendingOrder;
    if (pending != null) {
      final byFirst = {for (final g in groups) g.first.id: g};
      if (pending.length == byFirst.length && pending.every(byFirst.containsKey)) {
        groups = [for (final id in pending) byFirst[id]!];
      }
    }

    // Runs of one type, each its own reorderable list, so a group drags
    // within its type and the headers never sit between draggable rows.
    final sections = <List<List<EditableSetRow>>>[];
    for (final g in groups) {
      if (sections.isNotEmpty && sections.last.last.first.setType == g.first.setType) {
        sections.last.add(g);
      } else {
        sections.add([g]);
      }
    }
    final showHeaders = sections.any((sec) => !sec.first.first.setType.isWorking);

    Widget row(List<EditableSetRow> group, int indexInSection, List<List<EditableSetRow>> section) {
      final set = group.first;
      final oneRepMax = set.weightMode == 'percentage'
          ? lookupOneRepMax(
              basisExerciseId: set.basisExerciseId ?? widget.currentExerciseId,
              basisExerciseName: set.basisExerciseName ?? widget.currentExerciseName,
              byExerciseId: byId,
              byExerciseName: byName,
            )
          : null;
      final at = groups.indexOf(group);
      final sectionStart = groups.indexOf(section.first);
      return _GroupRow(
        key: ValueKey(set.id),
        index: indexInSection,
        group: group,
        unit: widget.unit,
        distanceUnit: distanceUnitFor(widget.exerciseDistanceUnit, ref.watch(distanceUnitProvider)),
        oneRepMax: oneRepMax,
        lastSetRpe: _effortOf(group),
        basisExerciseId: set.basisExerciseId ?? widget.currentExerciseId,
        basisExerciseName: set.basisExerciseName ?? widget.currentExerciseName,
        onTap: () => _edit(groups, group),
        onMore: () => _showActions(
          groups,
          group,
          moveUpTo: indexInSection > 0 ? at - 1 : null,
          moveDownTo: indexInSection < section.length - 1 ? at + 1 : null,
        ),
        sectionStart: sectionStart,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final section in sections) ...[
          if (showHeaders)
            SetTypeHeader(
              key: ValueKey('set_editor_header_${section.first.first.id}'),
              type: section.first.first.setType,
              padding: const EdgeInsets.fromLTRB(8, 10, 8, 2),
            ),
          ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            itemCount: section.length,
            onReorderItem: (oldIndex, newIndex) {
              final sectionStart = groups.indexOf(section.first);
              _reorder(groups, section[oldIndex], sectionStart + newIndex);
            },
            itemBuilder: (context, i) => row(section[i], i, section),
          ),
        ],
        const SizedBox(height: 8),
        // A bordered secondary button rather than a loose text link, so it
        // reads as an action. Which load the sets get is chosen in the sheet.
        Align(
          alignment: Alignment.centerLeft,
          child: _AddSetsButton(
            key: const Key('set_editor_add_sets'),
            label: 'Add sets',
            icon: Icons.add,
            tokens: tokens,
            onPressed: () => _add(thisExercise),
          ),
        ),
      ],
    );
  }
}

class _AddSetsButton extends StatelessWidget {
  const _AddSetsButton({
    super.key,
    required this.label,
    required this.icon,
    required this.tokens,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final NomorexTokens tokens;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      style: tokens.secondaryButtonStyle.copyWith(
        minimumSize: const WidgetStatePropertyAll(Size(0, 36)),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12)),
        textStyle: WidgetStatePropertyAll(tokens.buttonSmall),
        // 36px to look at, 48px to hit.
        tapTargetSize: MaterialTapTargetSize.padded,
      ),
      onPressed: onPressed,
      icon: Icon(icon, size: 16),
      label: Text(label),
    );
  }
}

/// One group of identical sets, read like a ledger line: "3 × 3" (count by
/// reps, `fg-1` tabular), the prescription ("60% of 1RM · RPE 8"; a fixed
/// load in mono, "Choose load" in `fg-3`), and for a percentage group the
/// viewer has a 1RM for, the load it resolves to in blue mono. The load ends
/// the line when everything fits and drops under the prescription when it
/// doesn't. Tapping the text edits the group; the drag handle and ⋯ are
/// separate controls beside it, aligned with the first line.
class _GroupRow extends StatelessWidget {
  const _GroupRow({
    super.key,
    required this.index,
    required this.group,
    required this.unit,
    required this.distanceUnit,
    required this.oneRepMax,
    required this.onTap,
    required this.onMore,
    required this.sectionStart,
    this.lastSetRpe,
    required this.basisExerciseId,
    required this.basisExerciseName,
  });

  /// Position within its section (for the drag listener and the divider).
  final int index;
  final List<EditableSetRow> group;
  final String unit;

  /// The unit this exercise's distances show in.
  final DistanceUnit distanceUnit;
  final OneRepMax? oneRepMax;

  /// How hard the group's last set was, while logging.
  final double? lastSetRpe;
  final VoidCallback onTap;
  final VoidCallback onMore;
  final int sectionStart;

  /// The lift a percentage group resolves against, for the "set PR" link
  /// when there's no 1RM.
  final String basisExerciseId;
  final String basisExerciseName;

  // Room for "10 × 8–12" on one line.
  static const _countWidth = 76.0;

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    final palette = tokens.palette;
    final theme = Theme.of(context);
    final body = theme.textTheme.bodyMedium!;
    final set = group.first;
    final isPct = set.weightMode == 'percentage';
    final isOpen = isOpenLoad(set.weightMode);
    final noLoad = isNoLoad(set.weightMode);
    final valueLabel = isPct
        ? formatPercentTarget(set.percentage, set.percentageMax)
        : isOpen
            ? 'Choose load'
            : noLoad
            ? 'No load'
            : (set.absoluteWeightKg != null
                ? formatWeightForPreference(set.absoluteWeightKg!, unit)
                : (unit == 'both' ? '? lbs / ? kg' : '? $unit'));
    final basisLabel = set.basisExerciseId != null ? (set.basisExerciseName ?? '1RM') : '1RM';
    final loadPart = isPct ? '$valueLabel of $basisLabel' : valueLabel;
    // A score ("for time") reads with the RPE after the load.
    final rpePart = [
      ?set.scoreMeasure?.scoreLabel,
      ?formatRpeTarget(set.rpeMin, set.rpeMax),
      ?lastSetRpeLabel(lastSetRpe),
    ].join(' · ');
    final prescription = [loadPart, if (rpePart.isNotEmpty) rpePart].join(' · ');
    // Only a fixed load is mono; the RPE after it reads in Inter like the rest.
    final loadStyle0 = isPct
        ? body.copyWith(color: palette.fg1)
        : isOpen || noLoad
            ? body.copyWith(color: palette.fg3)
            : tokens.weight.copyWith(color: palette.fg1);
    final prescriptionStyle = body.copyWith(color: palette.fg1);
    final prescriptionSpan = TextSpan(children: [
      TextSpan(text: loadPart, style: loadStyle0),
      if (rpePart.isNotEmpty) TextSpan(text: ' · $rpePart', style: body.copyWith(color: palette.fg2)),
    ]);
    final noOneRepMax = isPct && oneRepMax == null;
    final range = isPct && oneRepMax != null
        ? resolveSetWeightRangeKg(
            weightMode: set.weightMode,
            percentage: set.percentage,
            percentageMax: set.percentageMax,
            oneRepMaxKg: oneRepMax!.kg,
          )
        : null;
    final loadText = range == null
        ? null
        : formatResolvedWeightRange(range.low, range.high, unit, estimated: oneRepMax!.isEstimated);
    final loadStyle = tokens.weight.copyWith(color: palette.info);
    final countStyle = theme.textTheme.titleSmall!.copyWith(
      color: palette.fg1,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    final content = LayoutBuilder(
      builder: (context, constraints) {
        // The load ends the line only when the prescription and the load
        // both fit beside the count; otherwise it drops under the
        // prescription, indented to the same edge.
        var inline = true;
        if (loadText != null) {
          final scale = MediaQuery.textScalerOf(context);
          double width(String text, TextStyle style) =>
              (TextPainter(text: TextSpan(text: text, style: style), textDirection: TextDirection.ltr, textScaler: scale)
                    ..layout())
                  .width;
          final painter = TextPainter(text: prescriptionSpan, textDirection: TextDirection.ltr, textScaler: scale)
            ..layout();
          inline = _countWidth + painter.width + 12 + width(loadText, loadStyle) <= constraints.maxWidth;
        }
        final load = loadText == null
            ? null
            : Text(loadText, key: ValueKey('set_editor_resolved_${set.id}'), style: loadStyle);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: _countWidth, child: Text(_groupLabel(group, distanceUnit), style: countStyle)),
                Expanded(child: Text.rich(prescriptionSpan, style: prescriptionStyle)),
                if (inline && load != null) ...[const SizedBox(width: 12), load],
              ],
            ),
            if (!inline && load != null)
              Padding(padding: const EdgeInsets.only(left: _countWidth, top: 2), child: load),
          ],
        );
      },
    );

    final name = _groupName(group, distanceUnit);
    final spoken = [name, prescription, ?loadText, if (noOneRepMax) 'no 1RM yet'].join(', ');
    return DecoratedBox(
      decoration: BoxDecoration(
        border: index == 0 ? null : Border(top: BorderSide(color: palette.borderSubtle)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ReorderableDragStartListener(
            index: index,
            // Hidden from screen readers: the list gives each group move
            // up/down actions, and the ⋯ menu has Move up / Move down.
            child: ExcludeSemantics(
              child: Tooltip(
                message: 'Drag to reorder',
                child: SizedBox(
                  width: 40,
                  height: 48,
                  child: Icon(Icons.drag_indicator, size: 20, color: palette.fg3),
                ),
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Semantics(
              container: true,
              button: true,
              label: '$spoken. Edit',
              excludeSemantics: true,
              child: InkWell(
                key: ValueKey('set_group_${set.id}'),
                onTap: onTap,
                hoverColor: palette.bg3,
                borderRadius: BorderRadius.circular(NomorexSizes.radiusMd),
                child: Padding(
                  // 14px puts the 20px first line on the 48px controls' center.
                  padding: EdgeInsets.fromLTRB(4, 14, 4, noOneRepMax ? 2 : 14),
                  child: content,
                ),
              ),
                ),
                // Said plainly rather than left blank, with the PR that would
                // resolve it; outside the row's button so it's reachable alone.
                if (noOneRepMax)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4 + _countWidth, 0, 4, 12),
                    child: Text.rich(
                      TextSpan(children: [
                        TextSpan(text: 'No 1RM yet · ', style: tokens.bodySmall.copyWith(color: palette.fg3)),
                        WidgetSpan(
                          alignment: PlaceholderAlignment.middle,
                          child: SetPrLink(
                            exerciseId: basisExerciseId,
                            exerciseName: basisExerciseName,
                            style: tokens.bodySmall,
                          ),
                        ),
                      ]),
                      key: ValueKey('set_editor_no_1rm_${set.id}'),
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            key: ValueKey('set_group_more_${set.id}'),
            tooltip: 'Options for $name',
            icon: Icon(Icons.more_horiz, color: palette.fg3),
            onPressed: onMore,
          ),
        ],
      ),
    );
  }
}

/// The batch's set type, Working unless chosen otherwise. Three segments
/// announced by their labels, so a screen reader (and `getByRole`) finds
/// "Warm-up" directly.
/// A picker with its name above it ("Measured in", "Load"), so each of the
/// sheet's segmented choices says what it chooses.
class _PickerField extends StatelessWidget {
  const _PickerField({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(label, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            child,
          ],
        ),
      );
}

class _SetTypeChoice extends StatelessWidget {
  const _SetTypeChoice({required this.value, required this.onChanged});

  final SetType value;
  final ValueChanged<SetType> onChanged;

  @override
  Widget build(BuildContext context) {
    return _PickerField(
      label: 'Set type',
      child: SegmentedButton<SetType>(
        key: const Key('set_editor_set_type'),
        showSelectedIcon: false,
        segments: [
          for (final type in SetType.values)
            ButtonSegment<SetType>(
              value: type,
              label: Text(type.label, key: Key('set_editor_set_type_${type.dbValue}')),
            ),
        ],
        selected: {value},
        onSelectionChanged: (selection) => onChanged(selection.single),
      ),
    );
  }
}

/// Opens an "Add sets" sheet: a bottom sheet on a phone, a centered panel
/// on a wider screen. [builder] rebuilds through a [StatefulBuilder] as the
/// steppers change, so the preview reads back every tap.
Future<void> _showSetsSheet(
  BuildContext context,
  Widget Function(BuildContext ctx, StateSetter setState) builder,
) {
  Widget content() => StatefulBuilder(builder: builder);
  if (isMobile(context)) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      // Keeps the Add button above the keyboard while a value is typed.
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: content(),
      ),
    );
  }
  return showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: content(),
      ),
    ),
  );
}

/// The "Add sets" layout: a title, a live preview of what will be added,
/// the fields in [sections] (rows of one section sit together; a hairline
/// and space separate sections), and Cancel / "Add 3 sets" pinned at the
/// bottom on the floor color.
class _SetsSheet extends StatelessWidget {
  const _SetsSheet({
    required this.title,
    this.editing = false,
    required this.sets,
    required this.preview,
    required this.sections,
    required this.onAdd,
    this.busy = false,
    this.error,
  });

  final String title;

  /// Editing an existing group: the button saves rather than adds.
  final bool editing;
  final int sets;
  final Widget preview;
  final List<List<Widget>> sections;
  final VoidCallback onAdd;

  /// The save is in flight: the button spins and nothing can be pressed.
  final bool busy;

  /// Why the last save failed, shown above the buttons; the sheet stays open
  /// with everything as entered, so trying again is one tap.
  final String? error;

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    final palette = tokens.palette;
    // A bottom sheet draws its own drag handle above this; a dialog doesn't.
    final inSheet = isMobile(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(16, inSheet ? 0 : 12, 4, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                tooltip: 'Close',
                icon: Icon(Icons.close, color: palette.fg2),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                preview,
                const SizedBox(height: 8),
                for (final (i, section) in sections.where((s) => s.isNotEmpty).indexed) ...[
                  if (i > 0) Divider(height: 25, color: palette.borderSubtle),
                  ...section,
                ],
              ],
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: palette.bg0,
            border: Border(top: BorderSide(color: palette.borderSubtle)),
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, inSheet ? 16 : 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      error!,
                      key: const Key('set_editor_error'),
                      style: tokens.bodySmall.copyWith(color: palette.dangerText),
                    ),
                  ),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        style: tokens.secondaryButtonStyle,
                        onPressed: busy ? null : () => Navigator.of(context).pop(),
                        child: const Text('Cancel'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: FilledButton(
                        key: const Key('set_editor_add'),
                        onPressed: busy ? null : onAdd,
                        child: busy
                            ? SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(strokeWidth: 2, color: palette.fg2),
                              )
                            : Text('${editing ? 'Save' : 'Add'} $sets ${sets == 1 ? 'set' : 'sets'}'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// The batch read back the way a coach writes it, on a `bg-1` card.
class _Preview extends StatelessWidget {
  const _Preview({required this.line, this.detail});

  final InlineSpan line;
  final Widget? detail;

  @override
  Widget build(BuildContext context) {
    final palette = NomorexTokens.of(context).palette;
    return Container(
      key: const Key('set_editor_preview'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: palette.bg1,
        borderRadius: BorderRadius.circular(NomorexSizes.radiusLg),
        border: Border.all(color: palette.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(line),
          if (detail != null) ...[const SizedBox(height: 6), detail!],
        ],
      ),
    );
  }
}

/// "last set RPE 9": the effort answered for a batch that was already done.
String? lastSetRpeLabel(double? rpe) => rpe == null ? null : 'last set RPE ${formatRpe(rpe)}';

/// "8–10" or "5": reps on their own, for "3 × 8–10".
String _repsText(int reps, int? repsMax) =>
    repsMax == null || repsMax <= reps ? '$reps' : '$reps–$repsMax';

/// "100" or "102.5": a stepper value without a trailing ".0".
String _trimNumber(double v) {
  final text = v.toStringAsFixed(1);
  return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
}

/// "3 × 8–10 @ 70–75% · RPE 7": the count and [target] in `fg-1`, the load
/// in orange ink, the score and RPE in `fg-2`. A null [load] reads "· choose
/// load", unless the batch has [noLoad].
TextSpan _sentence(
  BuildContext context, {
  required int sets,
  required String target,
  required String? load,
  bool noLoad = false,
  bool loadIsMono = false,
  String? score,
  String? rpe,
  SetType setType = SetType.working,
}) {
  final tokens = NomorexTokens.of(context);
  final palette = tokens.palette;
  final base = Theme.of(context).textTheme.titleLarge!.copyWith(
        fontSize: 20,
        height: 26 / 20,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.2,
        color: palette.fg1,
        fontFeatures: const [FontFeature.tabularFigures()],
      );
  return TextSpan(
    style: base,
    children: [
      if (!setType.isWorking)
        TextSpan(
          text: '${setType.label} · ',
          // Tabular figures widen Inter's hyphen ("Warm - up"); there are no
          // digits here to steady.
          style: base.copyWith(color: palette.fg2, fontWeight: FontWeight.w500, fontFeatures: const []),
        ),
      TextSpan(text: '$sets × $target'),
      if (noLoad)
        const TextSpan()
      else if (load == null)
        TextSpan(text: ' · choose load', style: base.copyWith(color: palette.fg3, fontWeight: FontWeight.w500))
      else
        TextSpan(
          style: base.copyWith(color: palette.primaryText),
          children: [
            const TextSpan(text: ' @ '),
            TextSpan(
              text: load,
              style: loadIsMono ? tokens.weightLg.copyWith(color: palette.primaryText) : null,
            ),
          ],
        ),
      if (score != null)
        TextSpan(text: ' · $score', style: base.copyWith(color: palette.fg2, fontWeight: FontWeight.w500)),
      if (rpe != null)
        TextSpan(text: ' · $rpe', style: base.copyWith(color: palette.fg2, fontWeight: FontWeight.w500)),
    ],
  );
}

/// The basis lift's 1RM for the viewer, id first then name (see
/// [lookupOneRepMax]). Watched rather than read in a callback: the providers
/// are `keepAlive` but lazy, so `.asData` would read "no 1RM" before they
/// load.
OneRepMax? _watchOneRepMax(WidgetRef ref, String basisExerciseId, String basisExerciseName) {
  final byId = ref.watch(oneRepMaxProvider).asData?.value ?? const <String, OneRepMax>{};
  final byName = ref.watch(oneRepMaxByNameProvider).asData?.value ?? const <String, OneRepMax>{};
  return lookupOneRepMax(
    basisExerciseId: basisExerciseId,
    basisExerciseName: basisExerciseName,
    byExerciseId: byId,
    byExerciseName: byName,
  );
}

/// The %1RM preview: the sentence, then the load it resolves to in blue
/// mono, or that there's no 1RM to resolve against.
class _PercentPreview extends ConsumerWidget {
  const _PercentPreview({
    required this.sets,
    required this.target,
    this.score,
    required this.percentage,
    required this.percentageMax,
    required this.rpe,
    required this.basisExerciseId,
    required this.basisExerciseName,
    required this.unit,
    this.setType = SetType.working,
  });

  final int sets;

  /// What each set asks for: "8–10", "500 m".
  final String target;
  final String? score;
  final double percentage;
  final double? percentageMax;

  /// "RPE 8", as the sentence ends.
  final String? rpe;
  final String basisExerciseId;
  final String basisExerciseName;
  final String unit;
  final SetType setType;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = NomorexTokens.of(context);
    final palette = tokens.palette;
    final oneRepMax = _watchOneRepMax(ref, basisExerciseId, basisExerciseName);
    final top = percentageMax != null && percentageMax! > percentage ? percentageMax : null;

    final Widget detail;
    if (oneRepMax == null) {
      detail = Text(
        'No 1RM recorded for this lift',
        style: tokens.bodySmall.copyWith(color: palette.fg3),
      );
    } else {
      final range = resolveSetWeightRangeKg(
        weightMode: 'percentage',
        percentage: percentage,
        percentageMax: top,
        oneRepMaxKg: oneRepMax.kg,
      )!;
      detail = Wrap(
        crossAxisAlignment: WrapCrossAlignment.end,
        spacing: 8,
        children: [
          Text(
            formatResolvedWeightRange(range.low, range.high, unit, estimated: oneRepMax.isEstimated),
            key: const Key('set_editor_preview_load'),
            style: tokens.weightLg.copyWith(color: palette.info),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Text('each set', style: tokens.bodySmall),
          ),
        ],
      );
    }

    return _Preview(
      line: _sentence(
        context,
        sets: sets,
        target: target,
        load: formatPercentTarget(percentage, top),
        score: score,
        rpe: rpe,
        setType: setType,
      ),
      detail: detail,
    );
  }
}

/// "Based on [Back Squat ▾]" with the basis 1RM on the right, the 1RM the
/// percentages resolve against. The picker is unrestricted: any exercise in
/// the catalog can be the basis.
class _BasisRow extends ConsumerWidget {
  const _BasisRow({
    required this.exercises,
    required this.value,
    required this.currentExerciseName,
    required this.basisExerciseId,
    required this.basisExerciseName,
    required this.unit,
    required this.onChanged,
  });

  final List<Exercise> exercises;
  final Exercise? value;
  final String currentExerciseName;
  final String basisExerciseId;
  final String basisExerciseName;
  final String unit;
  final ValueChanged<Exercise?> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = NomorexTokens.of(context);
    final palette = tokens.palette;
    final oneRepMax = _watchOneRepMax(ref, basisExerciseId, basisExerciseName);
    final body = Theme.of(context).textTheme.bodyMedium!;

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Row(
        children: [
          Text('Based on', style: body.copyWith(color: palette.fg2)),
          const SizedBox(width: 8),
          Flexible(
            child: Container(
              height: 36,
              padding: const EdgeInsets.only(left: 12, right: 6),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: palette.borderDefault),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<Exercise?>(
                  key: const Key('set_editor_basis'),
                  value: value,
                  isDense: true,
                  isExpanded: true,
                  borderRadius: BorderRadius.circular(NomorexSizes.radiusLg),
                  icon: Icon(Icons.expand_more, size: 18, color: palette.fg2),
                  style: body.copyWith(color: palette.fg1, fontWeight: FontWeight.w500),
                  items: [
                    DropdownMenuItem<Exercise?>(
                      child: Text(currentExerciseName, overflow: TextOverflow.ellipsis),
                    ),
                    for (final ex in exercises)
                      DropdownMenuItem<Exercise?>(
                        value: ex,
                        child: Text(ex.name, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: onChanged,
                ),
              ),
            ),
          ),
          if (oneRepMax != null) ...[
            const SizedBox(width: 12),
            Text(
              '${oneRepMax.isEstimated ? 'Est. 1RM' : '1RM'} ${formatWeightForPreference(oneRepMax.kg, unit)}',
              style: tokens.weightSm.copyWith(color: oneRepMax.isEstimated ? palette.info : palette.fg2),
            ),
          ] else ...[
            // No 1RM for the basis lift: offer the PR entry right here so it
            // can be set before the sets are saved. Saving a PR invalidates
            // the 1RM providers, so the preview resolves when the user returns.
            const SizedBox(width: 8),
            SetPrLink(
              key: const Key('set_editor_basis_set_pr'),
              exerciseId: basisExerciseId,
              exerciseName: basisExerciseName,
              style: tokens.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

/// A field row: the label (plus [after], e.g. a One/Range toggle) on the
/// left and [trailing], usually a compact stepper, on the right. The label
/// and the stepper share one [Row], so the row reads as one field.
class _FieldRow extends StatelessWidget {
  const _FieldRow({required this.label, this.after, this.below, this.trailing});

  final String label;
  final Widget? after;
  final Widget? below;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    // The label gives way first, so a long one ("Calories") beside the
    // range toggle and stepper still fits a narrow phone.
    Widget left = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            label,
            style: Theme.of(context).textTheme.titleSmall,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (after != null) ...[const SizedBox(width: 10), after!],
      ],
    );
    if (below != null) {
      left = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [left, const SizedBox(height: 6), below!],
      );
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 60),
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: below != null ? 10 : 0),
        child: Row(
          children: [
            Expanded(child: Align(alignment: Alignment.centerLeft, child: left)),
            ?trailing,
          ],
        ),
      ),
    );
  }
}

/// The sheet's stepper: just − value +, with the theme's stepper chrome at a
/// row-sized value.
Widget _compactStepper({
  Key? key,
  required String label,
  required double value,
  required double min,
  double? max,
  required double step,
  required int decimals,
  required NomorexTokens tokens,
  required ValueChanged<double> onChanged,
  String Function(double value)? formatValue,
  double? Function(String text)? parseValue,
  TextInputType? keyboardType,
  String? widthSample,
}) =>
    NumberStepperField(
      key: key,
      compact: true,
      label: label,
      value: value,
      min: min,
      max: max,
      step: step,
      decimals: decimals,
      onChanged: onChanged,
      formatValue: formatValue,
      parseValue: parseValue,
      keyboardType: keyboardType,
      widthSample: widthSample,
      valueTextStyle: tokens.stepperValue.copyWith(fontSize: 20, height: 26 / 20),
      valueDecoration: tokens.stepperValueDecoration,
      decrementButtonStyle: tokens.stepperDecrementStyle,
      incrementButtonStyle: tokens.stepperIncrementStyle,
    );

Widget _setsCountRow({required int sets, required ValueChanged<int> onChanged}) => Builder(
      builder: (context) => _FieldRow(
        label: 'Sets',
        trailing: _compactStepper(
          label: 'Sets',
          value: sets.toDouble(),
          min: 1,
          step: 1,
          decimals: 0,
          tokens: NomorexTokens.of(context),
          onChanged: (v) => onChanged(v.round()),
        ),
      ),
    );

/// The small ONE | RANGE toggle beside a field's label. One control, one
/// tap flips it; announced as a switch named [label] ("Rep range").
class _OneRangeToggle extends StatelessWidget {
  const _OneRangeToggle({super.key, required this.label, required this.isRange, required this.onChanged});

  final String label;
  final bool isRange;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    final palette = tokens.palette;
    Widget segment(String text, bool on) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          color: on ? palette.primarySubtle : null,
          child: Text(text, style: tokens.weightXs.copyWith(color: on ? palette.primaryText : palette.fg3)),
        );
    return Semantics(
      label: label,
      toggled: isRange,
      excludeSemantics: true,
      child: InkWell(
        onTap: () => onChanged(!isRange),
        borderRadius: BorderRadius.circular(NomorexSizes.radiusSm),
        // 24px to look at, 48px to hit.
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(NomorexSizes.radiusSm),
              border: Border.all(color: palette.borderDefault),
            ),
            clipBehavior: Clip.antiAlias,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [segment('ONE', !isRange), segment('RANGE', isRange)],
            ),
          ),
        ),
      ),
    );
  }
}

/// The range top to save: null unless it's actually above [low], so a range
/// the author narrowed back down to one number is stored as a single value.
T? _rangeTop<T extends num>(T low, T? high) =>
    (high != null && high > low) ? high : null;

/// A field that's one value or a range ("7 to 9" reps, "67–72.5%"). The
/// label row carries a ONE | RANGE toggle and, for one value, the stepper;
/// a range drops to a second line of two steppers joined by "to". [max] is
/// null exactly when it's a single value.
class _RangeInput extends StatelessWidget {
  const _RangeInput({
    required this.value,
    required this.max,
    required this.label,
    required this.minLabel,
    required this.maxLabel,
    required this.switchLabel,
    required this.floor,
    this.ceiling,
    required this.step,
    required this.decimals,
    required this.spread,
    required this.valueKey,
    required this.switchKey,
    required this.maxKey,
    required this.onChanged,
    this.labelAction,
    this.allowRange = true,
    this.below,
    this.formatValue,
    this.parseValue,
    this.keyboardType,
    this.widthSample,
  });

  /// Off, it's a plain stepper: what was done is one number.
  final bool allowRange;

  /// Under the label, e.g. a distance's unit switch, where the label row
  /// has no room.
  final Widget? below;

  final double value;
  final double? max;
  /// How the steppers show and read their values (a time as "1:30"); plain
  /// numbers when null.
  final String Function(double value)? formatValue;
  final double? Function(String text)? parseValue;
  final TextInputType? keyboardType;
  /// The widest value the steppers keep room for (a time's "00:00:00").
  final String? widthSample;
  /// Stepper names for assistive tech: [label] alone, [minLabel] /
  /// [maxLabel] as a range.
  final String label;
  final String minLabel;
  final String maxLabel;
  final String switchLabel;
  final double floor;
  final double? ceiling;
  final double step;
  final int decimals;
  /// How far above [value] the top starts when the range is turned on.
  final double spread;
  final Key valueKey;
  final Key switchKey;
  final Key maxKey;
  final void Function(double value, double? max) onChanged;
  /// Shown after the toggle, e.g. RPE's remove button.
  final Widget? labelAction;

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    final top = max;
    final low = _compactStepper(
      key: valueKey,
      label: top == null ? label : minLabel,
      value: value,
      min: floor,
      max: ceiling,
      step: step,
      decimals: decimals,
      tokens: tokens,
      formatValue: formatValue,
      parseValue: parseValue,
      keyboardType: keyboardType,
      widthSample: widthSample,
      // Raising the bottom of a range past its top drags the top along, so
      // the pair can never be saved inverted.
      onChanged: (v) => onChanged(v, top == null ? null : (top < v ? v : top)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _FieldRow(
          label: label,
          after: !allowRange ? null : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _OneRangeToggle(
                key: switchKey,
                label: switchLabel,
                isRange: top != null,
                // The top starts [spread] above the bottom, never past
                // [ceiling].
                onChanged: (on) {
                  final c = ceiling;
                  final start = c != null && value + spread > c ? c : value + spread;
                  onChanged(value, on ? start : null);
                },
              ),
              ?labelAction,
            ],
          ),
          below: below,
          trailing: top == null ? low : null,
        ),
        if (top != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            // Side by side when both fit; stacked against the right edge,
            // where a single stepper sits, when they don't (two times
            // with room for "hh:mm:ss" are wider than a phone).
            child: OverflowBar(
              alignment: MainAxisAlignment.spaceBetween,
              overflowAlignment: OverflowBarAlignment.end,
              overflowSpacing: 8,
              children: [
                low,
                Text('to', style: tokens.bodySmall.copyWith(color: tokens.palette.fg3)),
                _compactStepper(
                  key: maxKey,
                  label: maxLabel,
                  value: top,
                  min: value,
                  max: ceiling,
                  step: step,
                  decimals: decimals,
                  tokens: tokens,
                  formatValue: formatValue,
                  parseValue: parseValue,
                  keyboardType: keyboardType,
                  widthSample: widthSample,
                  onChanged: (v) => onChanged(value, v),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// [_RangeInput] for a rep target: whole numbers from 1, starting a typical
/// two-rep spread ("7 to 9").
Widget _repTargetInput({
  required int reps,
  required int? repsMax,
  bool allowRange = true,
  required void Function(int reps, int? repsMax) onChanged,
}) =>
    _RangeInput(
      allowRange: allowRange,
      value: reps.toDouble(),
      max: repsMax?.toDouble(),
      label: 'Reps',
      minLabel: 'Min reps',
      maxLabel: 'Max reps',
      switchLabel: 'Rep range',
      floor: 1,
      step: 1,
      decimals: 0,
      spread: 2,
      valueKey: const Key('set_editor_reps'),
      switchKey: const Key('set_editor_rep_range_switch'),
      maxKey: const Key('set_editor_reps_max'),
      onChanged: (v, max) => onChanged(v.round(), max?.round()),
    );

/// Optional target effort for a batch. Off, it's an "Add target RPE" link;
/// on, an RPE field (1–10 in half steps, starting at 7) with its own range
/// toggle ("RPE 6–7") and a remove button. [rpeMin] is null exactly when no
/// RPE is prescribed. The `set_editor_rpe_switch` key is on whichever
/// control turns it on or off.
class _RpeTargetInput extends StatelessWidget {
  const _RpeTargetInput({
    required this.rpeMin,
    required this.rpeMax,
    required this.onChanged,
  });

  final double? rpeMin;
  final double? rpeMax;
  final void Function(double? rpeMin, double? rpeMax) onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = NomorexTokens.of(context).palette;
    final min = rpeMin;
    if (min == null) {
      return Align(
        alignment: Alignment.centerLeft,
        child: Semantics(
          toggled: false,
          child: TextButton.icon(
            key: const Key('set_editor_rpe_switch'),
            style: TextButton.styleFrom(
              foregroundColor: palette.primaryText,
              padding: const EdgeInsets.symmetric(horizontal: 0),
            ),
            onPressed: () => onChanged(7, null),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Add target RPE'),
          ),
        ),
      );
    }
    return _RangeInput(
      value: min,
      max: rpeMax,
      label: 'RPE',
      minLabel: 'Min RPE',
      maxLabel: 'Max RPE',
      switchLabel: 'RPE range',
      floor: kRpeMin,
      ceiling: kRpeMax,
      step: kRpeStep,
      decimals: 1,
      spread: 1,
      valueKey: const Key('set_editor_rpe'),
      switchKey: const Key('set_editor_rpe_range_switch'),
      maxKey: const Key('set_editor_rpe_max'),
      onChanged: onChanged,
      labelAction: IconButton(
        key: const Key('set_editor_rpe_switch'),
        tooltip: 'Remove target RPE',
        icon: Icon(Icons.close, size: 18, color: palette.fg3),
        onPressed: () => onChanged(null, null),
      ),
    );
  }
}

/// What an existing group of identical sets prescribes, to open a sets
/// sheet pre-filled for editing it.
class SetsSheetInitial {
const SetsSheetInitial({
  required this.sets,
  required this.reps,
  this.repsMax,
  this.target = SetMeasureTarget.reps,
  this.percentage,
  this.percentageMax,
  this.weightKg,
  this.noLoad = false,
  this.basisExerciseId,
  this.basisExerciseName,
  this.rpeMin,
  this.rpeMax,
  this.setType = SetType.working,
  this.lockCount = false,
});

/// The group [row] starts, as [sets] sets.
factory SetsSheetInitial.fromRow(EditableSetRow row, {required int sets, bool lockCount = false}) => SetsSheetInitial(
      sets: sets,
      reps: row.targetReps ?? 1,
      repsMax: row.targetRepsMax,
      target: SetMeasureTarget(
        measure: row.measure,
        amount: row.targetAmount,
        amountMax: row.targetAmountMax,
        score: row.scoreMeasure,
        distanceUnit: row.distanceUnit,
      ),
      percentage: row.percentage,
      percentageMax: row.percentageMax,
      weightKg: row.absoluteWeightKg,
      noLoad: row.weightMode == 'none',
      basisExerciseId: row.basisExerciseId,
      basisExerciseName: row.basisExerciseName,
      rpeMin: row.rpeMin,
      rpeMax: row.rpeMax,
      setType: row.setType,
      lockCount: lockCount,
    );

final int sets;
final int reps;
final int? repsMax;

/// What each set asks for: reps ([reps]) or a time, distance or calories
/// amount, and any score.
final SetMeasureTarget target;
final double? percentage;
final double? percentageMax;

/// Null for an open load.
final double? weightKg;

/// No load at all (`weight_mode = 'none'`).
final bool noLoad;

/// Null when the 1RM is the exercise's own.
final String? basisExerciseId;
final String? basisExerciseName;
final double? rpeMin;
final double? rpeMax;
final SetType setType;

/// Editing exactly [sets] sets ("Edit the last set only"): the sheet hides the
/// Sets stepper, so editing one set can't quietly add more.
final bool lockCount;
}

/// Saves the weight sheet's choice as [exercise]'s defaults, for one of the
/// lifter's own exercises; null (nothing offered) for an official one, whose
/// defaults only admins set.
FutureOr<void> Function(ExerciseDefaults)? rememberDefaultsFor(WidgetRef ref, Exercise? exercise) {
  if (exercise == null || exercise.isPredefined) return null;
  return (d) => ref.read(exercisesProvider.notifier).setCustomDefaults(exercise.id, d);
}

/// Whether the lifter has a 1RM for the exercise ([exerciseId], else by
/// [exerciseName]), awaited rather than read, so a 1RM that hasn't loaded yet
/// doesn't read as none.
Future<bool> hasOneRepMaxFor(WidgetRef ref, String exerciseId, String exerciseName) async {
  try {
    final byId = await ref.read(oneRepMaxProvider.future);
    final byName = await ref.read(oneRepMaxByNameProvider.future);
    return lookupOneRepMax(
          basisExerciseId: exerciseId,
          basisExerciseName: exerciseName,
          byExerciseId: byId,
          byExerciseName: byName,
        ) !=
        null;
  } catch (_) {
    return false;
  }
}

/// What a blank sheet for [exercise] starts from: its catalog defaults (an
/// Assault Bike on calories with no load), else a lift measured in reps
/// starts on 70% of its 1RM when the lifter has one ([hasOneRepMax]) and on a
/// fixed weight when not. Null for plain reps × weight.
SetsSheetInitial? exerciseSheetDefaults(Exercise? exercise, {bool hasOneRepMax = false}) {
  final measure = exercise?.defaultMeasure ?? SetMeasure.reps;
  final score = exercise?.defaultScoreMeasure;
  final noLoad = exercise?.startsWithoutLoad ?? false;
  final percent = !noLoad && measure.isReps && hasOneRepMax;
  if (measure.isReps && score == null && !noLoad && !percent) return null;
  return SetsSheetInitial(
    sets: 1,
    reps: 1,
    target: SetMeasureTarget(measure: measure, score: score == measure ? null : score),
    weightKg: 0,
    noLoad: noLoad,
    percentage: percent ? 70.0 : null,
  );
}

/// What an add sheet opens with: the exercise's last group, whole: count,
/// reps or amount, load (a fixed weight, %1RM and its basis, on the day or
/// none), score, RPE and type. So "2 × 8 @ 145 lbs" then Add sets opens at
/// 2 × 8 @ 145 lbs, one tap from the next weight. "Last" is by place in the
/// list, which keeps warm-ups first, so after adding a warm-up below working
/// sets the next sheet starts from the last working group. With no sets at
/// all, the sheet starts from [exercise]'s catalog defaults
/// ([exerciseSheetDefaults]), or blank.
SetsSheetInitial? addSheetPrefill(List<EditableSetRow> sets, {Exercise? exercise, bool hasOneRepMax = false}) {
  if (sets.isEmpty) return exerciseSheetDefaults(exercise, hasOneRepMax: hasOneRepMax);
  final group = groupEditableSets(sets).last;
  return SetsSheetInitial.fromRow(group.first, sets: group.length);
}

/// What the sheets show each measure as in their picker: short enough that
/// four fit a phone's row.
String _measureChip(SetMeasure m) => m == SetMeasure.calories ? 'Cal' : m.label;

/// A sheet's "what each set asks for" while it's open: the measure, the reps
/// or the amount (in the unit it's typed in), and the score. Shared by both
/// sheets, which hold one each and rebuild it through their `setState`.
class _TargetDraft {
  _TargetDraft(SetsSheetInitial? from, this.distanceUnit, {this.logging = false})
      : reps = from?.reps ?? 1,
        repsMax = logging ? null : from?.repsMax,
        measure = from?.target.measure ?? SetMeasure.reps,
        score = logging ? null : from?.target.score,
        distanceInput = distanceInputUnitFor(500, from?.target.distanceUnit ?? distanceUnit) {
    final t = from?.target;
    if (t != null && !measure.isReps && t.amount != null) {
      if (measure == SetMeasure.distance) {
        // In the unit the set was written in, when it records one.
        distanceInput = distanceInputUnitFor(t.amount!, t.distanceUnit ?? distanceUnit);
        _exactLow = t.amount;
        _exactHigh = t.amountMax;
        amount = metersToInput(t.amount!, distanceInput);
        amountMax = t.amountMax == null ? null : metersToInput(t.amountMax!, distanceInput);
      } else {
        amount = t.amount!;
        amountMax = t.amountMax;
      }
    } else {
      amount = _defaultAmount(measure);
    }
    if (logging) amountMax = _exactHigh = null;
  }

  /// Recording what was done: one number, no range, and no score to fill in.
  final bool logging;

  /// The exercise's or lifter's unit, which a new distance starts in.
  final DistanceUnit distanceUnit;
  int reps;
  int? repsMax;
  SetMeasure measure;
  SetMeasure? score;

  /// Seconds, calories, or a distance in [distanceInput].
  late double amount;
  double? amountMax;
  DistanceInputUnit distanceInput;

  /// The stored meters the sheet opened with, kept exactly while the value
  /// shown for them isn't changed ([metersFromInput]).
  double? _exactLow;
  double? _exactHigh;

  double _defaultAmount(SetMeasure m) => switch (m) {
        SetMeasure.time => 60,
        SetMeasure.calories => 10,
        SetMeasure.distance => distanceInput.decimals == 0 ? 500 : 1,
        SetMeasure.reps => 0,
      };

  void setMeasure(SetMeasure m) {
    if (m == measure) return;
    measure = m;
    if (score == m) score = null;
    distanceInput = distanceInputUnitFor(500, distanceUnit);
    _exactLow = _exactHigh = null;
    amount = _defaultAmount(m);
    amountMax = null;
  }

  /// Types the distance in [next] (m, km, yd or mi), keeping the distance.
  void setDistanceInput(DistanceInputUnit next) {
    if (next == distanceInput) return;
    final low = metersFromInput(amount, distanceInput, exactMeters: _exactLow);
    final high = amountMax == null ? null : metersFromInput(amountMax!, distanceInput, exactMeters: _exactHigh);
    _exactLow = low;
    _exactHigh = high;
    distanceInput = next;
    amount = metersToInput(low, next);
    // A few meters shown in km round to 0, below the field's floor.
    final floor = next.decimals == 0 ? 1.0 : 0.01;
    if (amount < floor) amount = floor;
    amountMax = high == null ? null : metersToInput(high, next);
  }

  /// What each set asks for, in seconds, meters or calories.
  SetMeasureTarget get target {
    if (measure.isReps) return SetMeasureTarget(score: score);
    double stored(double v, double? exact) =>
        measure == SetMeasure.distance ? metersFromInput(v, distanceInput, exactMeters: exact) : v;
    final low = stored(amount, _exactLow);
    final top = _rangeTop(amount, amountMax);
    return SetMeasureTarget(
      measure: measure,
      amount: low,
      amountMax: top == null ? null : stored(top, _exactHigh),
      score: score,
      distanceUnit: measure == SetMeasure.distance ? distanceInput.system : null,
    );
  }

  /// "8–10", "50 reps" (no load), "500 m", "1:00", "15 cal".
  String targetText({required bool withRepsWord}) {
    if (measure.isReps) {
      final r = _repsText(reps, repsMax);
      return withRepsWord ? '$r ${reps == 1 && (repsMax == null || repsMax! <= reps) ? 'rep' : 'reps'}' : r;
    }
    final t = target;
    return formatMeasureAmount(measure, t.amount!, t.amountMax, distanceInput.system);
  }

  /// The measure picker, the reps or amount, and the score.
  List<Widget> fields(StateSetter setState) => [
        _MeasureChoice(value: measure, onChanged: (m) => setState(() => setMeasure(m))),
        if (measure.isReps)
          _repTargetInput(
            reps: reps,
            repsMax: repsMax,
            allowRange: !logging,
            onChanged: (r, max) => setState(() {
              reps = r;
              repsMax = max;
            }),
          )
        else
          _amountInput(setState),
        if (!logging) _ScoreInput(
          measure: measure,
          score: score,
          onChanged: (v) => setState(() => score = v),
        ),
      ];

  Widget _amountInput(StateSetter setState) {
    final (label, floor, ceiling, step, decimals, spread) = switch (measure) {
      SetMeasure.time => ('Time', 1.0, 86400.0, 15.0, 1, 30.0),
      SetMeasure.calories => ('Calories', 1.0, 10000.0, 1.0, 0, 5.0),
      // The unit is on the switch under the stepper: "Distance (yd)" beside
      // the range toggle and stepper doesn't fit a phone's row.
      _ => (
          'Distance',
          distanceInput.decimals == 0 ? 1.0 : 0.01,
          double.parse((1000000 / distanceInput.meters).toStringAsFixed(distanceInput.decimals)),
          switch (distanceInput) {
            DistanceInputUnit.m || DistanceInputUnit.yd => 50.0,
            DistanceInputUnit.km => 0.5,
            DistanceInputUnit.mi => 0.25,
          },
          distanceInput.decimals,
          switch (distanceInput) {
            DistanceInputUnit.m || DistanceInputUnit.yd => 100.0,
            DistanceInputUnit.km => 1.0,
            DistanceInputUnit.mi => 0.5,
          },
        ),
    };
    final name = measure == SetMeasure.calories ? 'Calorie' : measure.label;
    final isTime = measure == SetMeasure.time;
    return _RangeInput(
      allowRange: !logging,
      value: amount,
      max: amountMax,
      label: label,
      minLabel: 'Min ${measure.label.toLowerCase()}',
      maxLabel: 'Max ${measure.label.toLowerCase()}',
      switchLabel: '$name range',
      floor: floor,
      ceiling: ceiling,
      step: step,
      decimals: decimals,
      spread: spread,
      valueKey: const Key('set_editor_amount'),
      switchKey: const Key('set_editor_amount_range_switch'),
      maxKey: const Key('set_editor_amount_max'),
      formatValue: isTime ? formatSetTime : null,
      parseValue: isTime ? parseSetTime : null,
      keyboardType: isTime ? TextInputType.datetime : null,
      // Up to 24 hours, so room for "h:mm:ss" from the start.
      widthSample: isTime ? kSetTimeWidthSample : null,
      onChanged: (v, max) => setState(() {
        amount = v;
        amountMax = max;
      }),
      below: measure == SetMeasure.distance
          ? UnitToggle.choice(
              key: const Key('set_editor_distance_unit'),
              value: distanceInput.symbol,
              // Every unit, whatever the lifter's: a piece written in miles
              // is saved, and read, in miles.
              options: const [('m', 'Meters'), ('km', 'Kilometers'), ('yd', 'Yards'), ('mi', 'Miles')],
              onChanged: (u) => setState(
                () => setDistanceInput(DistanceInputUnit.values.firstWhere((d) => d.symbol == u)),
              ),
            )
          : null,
    );
  }
}

/// Reps, time, distance or calories: what each set of the batch asks for.
class _MeasureChoice extends StatelessWidget {
  const _MeasureChoice({required this.value, required this.onChanged});

  final SetMeasure value;
  final ValueChanged<SetMeasure> onChanged;

  @override
  Widget build(BuildContext context) => _PickerField(
        label: 'Measured in',
        child: SegmentedButton<SetMeasure>(
          key: const Key('set_editor_measure'),
          showSelectedIcon: false,
          segments: [
            for (final m in SetMeasure.values)
              ButtonSegment<SetMeasure>(
                value: m,
                label: Text(_measureChip(m), key: Key('set_editor_measure_${m.dbValue}')),
              ),
          ],
          selected: {value},
          onSelectionChanged: (selection) => onChanged(selection.single),
        ),
      );
}

/// An optional second metric the lifter records ("500 m for time"). Off, an
/// "Add score" link; on, the other three measures and a remove button. The
/// `set_editor_score_switch` key is on whichever control turns it on or off.
class _ScoreInput extends StatelessWidget {
  const _ScoreInput({required this.measure, required this.score, required this.onChanged});

  final SetMeasure measure;
  final SetMeasure? score;
  final ValueChanged<SetMeasure?> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = NomorexTokens.of(context).palette;
    final current = score;
    if (current == null) {
      return Align(
        alignment: Alignment.centerLeft,
        child: Semantics(
          toggled: false,
          child: TextButton.icon(
            key: const Key('set_editor_score_switch'),
            style: TextButton.styleFrom(
              foregroundColor: palette.primaryText,
              padding: const EdgeInsets.symmetric(horizontal: 0),
            ),
            // Time is what most pieces are scored by; a timed piece is
            // scored by distance.
            onPressed: () => onChanged(measure == SetMeasure.time ? SetMeasure.distance : SetMeasure.time),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Add score'),
          ),
        ),
      );
    }
    // The picker gets a line of its own: beside the label it doesn't fit a
    // phone's row.
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text('Score', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(width: 4),
              IconButton(
                key: const Key('set_editor_score_switch'),
                tooltip: 'Remove score',
                icon: Icon(Icons.close, size: 18, color: palette.fg3),
                onPressed: () => onChanged(null),
              ),
            ],
          ),
          SegmentedButton<SetMeasure>(
        key: const Key('set_editor_score'),
        showSelectedIcon: false,
        segments: [
          for (final m in SetMeasure.values)
            if (m != measure)
              ButtonSegment<SetMeasure>(
                value: m,
                label: Text(_measureChip(m), key: Key('set_editor_score_${m.dbValue}')),
              ),
        ],
        selected: {current},
        onSelectionChanged: (selection) => onChanged(selection.single),
      ),
        ],
      ),
    );
  }
}

/// A batch's load: a fixed weight, a %1RM, chosen on the day, or none.
enum _Load {
  weight('Weight'),
  percentage('%1RM'),
  open('On the day'),
  none('No load');

  const _Load(this.label);
  final String label;
}

class _LoadChoice extends StatelessWidget {
  const _LoadChoice({required this.value, required this.onChanged, this.logging = false});

  /// Already done, so there's no weight left to pick "On the day".
  final bool logging;
  final _Load value;
  final ValueChanged<_Load> onChanged;

  @override
  Widget build(BuildContext context) => _PickerField(
        label: 'Load',
        child: SegmentedButton<_Load>(
          key: const Key('set_editor_load'),
          showSelectedIcon: false,
          segments: [
            for (final l in _Load.values)
              if (!logging || l != _Load.open) ButtonSegment<_Load>(
                value: l,
                label: Text(l.label, key: Key('set_editor_load_${l.name}')),
              ),
          ],
          selected: {value},
          onSelectionChanged: (selection) => onChanged(selection.single),
        ),
      );
}

/// Runs a sheet's save and keeps the sheet open until it resolves: the
/// button spins meanwhile, a failure shows in the sheet with everything still
/// entered, and only a success closes it.
Future<void> _submitSheet(
  BuildContext ctx,
  StateSetter setState,
  void Function(bool busy, String? error) setStatus,
  FutureOr<void> Function() save,
) async {
  setState(() => setStatus(true, null));
  try {
    await save();
    if (ctx.mounted) Navigator.pop(ctx);
  } catch (_) {
    if (ctx.mounted) setState(() => setStatus(false, "Couldn't save the sets. Check your connection and try again."));
  }
}

/// The defaults the sheet's measure, score and load amount to, or
/// null when they're what [current] already says (bodyweight and no load
/// count as the same: the sheet doesn't tell them apart). The distance unit
/// is kept as it is.
ExerciseDefaults? _chosenDefaults(_TargetDraft draft, _Load load, ExerciseDefaults? current) {
  final now = current ?? ExerciseDefaults.none;
  final measure = draft.measure.isReps ? null : draft.measure;
  final chosen = ExerciseDefaults(
    measure: measure,
    score: draft.score,
    load: load == _Load.none ? 'none' : (measure == null ? null : 'weighted'),
    distanceUnit: now.distanceUnit,
  ).valid;
  String? loadOf(ExerciseDefaults d) => d.load == 'bodyweight' ? 'none' : (d.load == 'weighted' ? null : d.load);
  final same = chosen.measure == now.measure && chosen.score == now.score && loadOf(chosen) == loadOf(now);
  return same ? null : chosen;
}


/// The "Add sets" sheet: what each set asks for, and its load: a fixed
/// weight, a %1RM of a basis lift, one chosen on the day, or none at all.
/// Adds a batch, or with [initial] edits an existing group: it opens filled
/// in, reads "Save" and hands back the whole group. [prefill] opens an add
/// sheet filled in instead (the last batch, from [addSheetPrefill]), still
/// reading "Add".
///
/// A %1RM batch goes to [onAddPercentage] as one [ParsedSet] per set, all
/// alike; any other load goes to [onAddAbsolute]. Both prescriptions clear
/// the other load's columns, so an edit can switch a group between them.
///
/// With [logging] the sets were already done: see [SetEditorLogging].
/// [lastSetRpe] is the effort answered before, when editing.
Future<void> showSetsSheet(
BuildContext context, {
required List<Exercise> exercises,
required String currentExerciseId,
required String currentExerciseName,
required String unit,
DistanceUnit distanceUnit = DistanceUnit.metric,
required FutureOr<void> Function(List<ParsedSet> sets) onAddPercentage,
required FutureOr<void> Function(AbsoluteSetBatch batch) onAddAbsolute,
SetsSheetInitial? initial,
SetsSheetInitial? prefill,
bool logging = false,
double? lastSetRpe,
ExerciseDefaults? defaults,
FutureOr<void> Function(ExerciseDefaults defaults)? onRememberDefaults,
}) async {
  final from = initial ?? prefill;
  var sets = from?.sets ?? 1;
  final draft = _TargetDraft(from, distanceUnit, logging: logging);
  var load = from == null
      ? _Load.weight
      : from.noLoad
          ? _Load.none
          : from.percentage != null
              ? _Load.percentage
              : from.weightKg == null
                  ? (logging ? _Load.weight : _Load.open)
                  : _Load.weight;
  // Every load keeps its own value while the sheet is open, so switching
  // back and forth loses nothing; only the chosen one is saved.
  var percentage = from?.percentage ?? 70.0;
  double? percentageMax = logging ? null : from?.percentageMax;
  var dialogUnit = unit == 'both' ? 'kg' : unit;
  final initialKg = from?.weightKg ?? 0.0;
  var weightDisplay = dialogUnit == 'lbs' ? kgToLbs(initialKg) : initialKg;
  double? rpeMin = logging ? null : from?.rpeMin;
  double? rpeMax = logging ? null : from?.rpeMax;
  var effort = lastSetRpe;
  var setType = from?.setType ?? SetType.working;
  // Off until the lifter turns it on; offered only while what's chosen
  // differs from the exercise's defaults.
  var remember = false;
  // The dropdown matches by identity, so the basis has to be one of its
  // entries; a basis missing from the catalog (another user's lift on a
  // copy) is added so editing doesn't silently reset it.
  var pickable = exercises;
  Exercise? basisExercise;
  final basisId = from?.basisExerciseId;
  if (basisId != null && basisId != currentExerciseId) {
    basisExercise = exercises.where((e) => e.id == basisId).firstOrNull;
    if (basisExercise == null) {
      basisExercise = Exercise(id: basisId, name: from?.basisExerciseName ?? 'Other lift', isPredefined: false);
      pickable = [basisExercise, ...exercises];
    }
  }
  final editing = initial != null;
  var busy = false;
  String? error;

  await _showSetsSheet(
    context,
    (ctx, setState) {
      final tokens = NomorexTokens.of(ctx);
      final weightLabel = 'Weight ($dialogUnit)';
      final rpeText = logging ? lastSetRpeLabel(effort) : formatRpeTarget(rpeMin, rpeMax);
      final Widget preview;
      if (load == _Load.percentage) {
        preview = _PercentPreview(
          sets: sets,
          target: draft.targetText(withRepsWord: false),
          score: draft.score?.scoreLabel,
          percentage: percentage,
          percentageMax: percentageMax,
          rpe: rpeText,
          basisExerciseId: basisExercise?.id ?? currentExerciseId,
          basisExerciseName: basisExercise?.name ?? currentExerciseName,
          unit: unit,
          setType: setType,
        );
      } else {
        preview = _Preview(
          line: _sentence(
            ctx,
            sets: sets,
            target: draft.targetText(withRepsWord: load == _Load.none),
            load: load == _Load.weight ? '${_trimNumber(weightDisplay)} $dialogUnit' : null,
            noLoad: load == _Load.none,
            loadIsMono: true,
            score: draft.score?.scoreLabel,
            rpe: rpeText,
            setType: setType,
          ),
          detail: load == _Load.open
              ? Text('The lifter picks the weight on the day', style: tokens.bodySmall)
              : null,
        );
      }
      return _SetsSheet(
        title: '${editing ? 'Edit sets' : 'Add sets'} · $currentExerciseName',
        editing: editing,
        sets: sets,
        busy: busy,
        error: error,
        preview: preview,
        sections: [
          // What each set is: how many, and how much of what.
          [
            if (!(initial?.lockCount ?? false)) _setsCountRow(sets: sets, onChanged: (v) => setState(() => sets = v)),
            ...draft.fields(setState),
          ],
          // What it's lifted with.
          [
            // "Vert Pull 3x7-9, %1RM NA" is chosen on the day; an Assault
            // Bike or a plank has no load at all. Either hides the weight
            // rather than saving a misleading 0 kg.
            _LoadChoice(value: load, logging: logging, onChanged: (v) => setState(() => load = v)),
            if (load == _Load.percentage) ...[
              _BasisRow(
                exercises: pickable,
                value: basisExercise,
                currentExerciseName: currentExerciseName,
                basisExerciseId: basisExercise?.id ?? currentExerciseId,
                basisExerciseName: basisExercise?.name ?? currentExerciseName,
                unit: unit,
                onChanged: (v) => setState(() => basisExercise = v),
              ),
              // One %1RM (or range) shared by the whole batch keeps the sheet
              // a fixed height; wave-loading is another batch at the next
              // percentage. One decimal so half-percent prescriptions like
              // 72.5% can be typed; the +/- step stays 5.
              _RangeInput(
                allowRange: !logging,
                value: percentage,
                max: percentageMax,
                label: '%1RM',
                minLabel: 'Min %1RM',
                maxLabel: 'Max %1RM',
                switchLabel: '%1RM range',
                // The database accepts above 0 and up to 200% (#36), the same
                // bounds an AI import accepts.
                floor: kMinSetPercentage,
                ceiling: kMaxSetPercentage,
                step: 5,
                decimals: 1,
                spread: 5,
                valueKey: const Key('set_editor_pct'),
                switchKey: const Key('set_editor_pct_range_switch'),
                maxKey: const Key('set_editor_pct_max'),
                onChanged: (v, max) => setState(() {
                  percentage = v;
                  percentageMax = max;
                }),
              ),
            ],
            if (load == _Load.weight)
              _FieldRow(
                label: weightLabel,
                // Under the label rather than beside it: beside it, the
                // label, toggle and stepper don't fit a phone's row.
                below: UnitToggle(
                  preference: unit,
                  value: dialogUnit,
                  onChanged: (newUnit) => setState(() {
                    if (newUnit == dialogUnit) return;
                    weightDisplay = newUnit == 'lbs' ? kgToLbs(weightDisplay) : lbsToKg(weightDisplay);
                    dialogUnit = newUnit;
                  }),
                ),
                trailing: _compactStepper(
                  label: weightLabel,
                  value: weightDisplay,
                  min: 0,
                  step: dialogUnit == 'lbs' ? 5.0 : 2.5,
                  decimals: 1,
                  tokens: tokens,
                  onChanged: (v) => setState(() => weightDisplay = v),
                ),
              ),
          ],
          // How it's marked and how hard it should feel.
          [
            _SetTypeChoice(value: setType, onChanged: (v) => setState(() => setType = v)),
            if (logging)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: EffortQuestion(
                  keyPrefix: 'set_editor',
                  question: 'After the last set, how many more could you have done?',
                  hint: 'Optional. It helps keep your maxes right.',
                  repsLeft: repsLeftForRpe(effort),
                  onChanged: (left) => setState(() => effort = left == null ? null : rpeForRepsLeft(left)),
                ),
              )
            else _RpeTargetInput(
              rpeMin: rpeMin,
              rpeMax: rpeMax,
              onChanged: (min, max) => setState(() {
                rpeMin = min;
                rpeMax = max;
              }),
            ),
            if (onRememberDefaults != null && !editing && _chosenDefaults(draft, load, defaults) != null)
              SwitchListTile(
                key: const Key('set_editor_remember_defaults'),
                contentPadding: EdgeInsets.zero,
                value: remember,
                onChanged: (v) => setState(() => remember = v),
                title: Text('Start $currentExerciseName sets like this'),
                subtitle: Text(_chosenDefaults(draft, load, defaults)!.summary ?? 'Reps × weight'),
              ),
          ],
        ],
        onAdd: () => _submitSheet(ctx, setState, (b, e) {
          busy = b;
          error = e;
        }, () async {
          final chosen = remember ? _chosenDefaults(draft, load, defaults) : null;
          final rpeTop = rpeMin == null ? null : _rangeTop(rpeMin!, rpeMax);
          if (load == _Load.percentage) {
            await onAddPercentage([
              for (var i = 0; i < sets; i++)
                ParsedSet(
                  draft.reps,
                  percentage,
                  basisExerciseId: basisExercise?.id,
                  targetRepsMax: _rangeTop(draft.reps, draft.repsMax),
                  target: draft.target,
                  percentageMax: _rangeTop(percentage, percentageMax),
                  rpeMin: rpeMin,
                  rpeMax: rpeTop,
                  setType: setType,
                  lastSetRpe: effort,
                ),
            ]);
          } else {
            await onAddAbsolute(AbsoluteSetBatch(
              sets: sets,
              reps: draft.reps,
              repsMax: _rangeTop(draft.reps, draft.repsMax),
              target: draft.target,
              noLoad: load == _Load.none,
              weightKg: load != _Load.weight
                  ? null
                  : (dialogUnit == 'lbs' ? lbsToKg(weightDisplay) : weightDisplay),
              rpeMin: rpeMin,
              rpeMax: rpeTop,
              setType: setType,
              lastSetRpe: effort,
            ));
          }
          if (chosen != null) await onRememberDefaults!(chosen);
        }),
      );
    },
  );
}
