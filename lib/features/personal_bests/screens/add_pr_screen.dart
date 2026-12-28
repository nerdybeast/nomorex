import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../models/personal_best.dart';
import '../providers/personal_bests_provider.dart';
import '../utils/current_max.dart';
import '../utils/lift_labels.dart';
import '../utils/pr_records.dart';
import '../widgets/use_as_current_max_sheet.dart';
import '../../exercises/models/exercise.dart';
import '../../exercises/providers/exercises_provider.dart';
import '../../exercises/widgets/exercise_picker.dart';
import '../../profile/providers/profile_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/one_rep_max_formula.dart';
import '../../../core/utils/weight_converter.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../shared/widgets/confirm_dialog.dart';
import '../../../shared/widgets/info_panel.dart';
import '../../../shared/widgets/number_stepper_field.dart';
import '../../../shared/widgets/unit_toggle.dart';

class AddPrScreen extends ConsumerStatefulWidget {
  const AddPrScreen({super.key, this.exerciseId, this.initialWeightKg, this.initialReps});
  final String? exerciseId;
  final double? initialWeightKg;
  final int? initialReps;

  @override
  ConsumerState<AddPrScreen> createState() => _AddPrScreenState();
}

class _AddPrScreenState extends ConsumerState<AddPrScreen> {
  final _formKey = GlobalKey<FormState>();
  Exercise? _selectedExercise;
  double _weight = 0;
  int _reps = 1;
  final _notesController = TextEditingController();
  DateTime _selectedDate = DateTime.now();
  bool _loading = false;
  String? _error;
  late String _entryUnit;

  @override
  void initState() {
    super.initState();
    final preference = ref.read(unitPreferenceProvider);
    _entryUnit = preference == 'both' ? 'kg' : preference;
    if (widget.initialWeightKg != null) {
      _weight = _entryUnit == 'lbs' ? kgToLbs(widget.initialWeightKg!) : widget.initialWeightKg!;
    }
    if (widget.initialReps != null) _reps = widget.initialReps!;
  }

  // Flips exactly once (false -> true) once we've had a chance to resolve
  // widget.exerciseId against the loaded exercise list (or determined there's
  // nothing to resolve). Used as an ExercisePicker key so it remounts exactly
  // once at that moment — see the ExercisePicker build() below for why.
  bool _prefilledFromArg = false;

  // Bumped after a custom exercise is created so the picker remounts and
  // re-reads `selected` as its initial text. Autocomplete only honors
  // initialValue on first mount, so without this the field keeps whatever was
  // typed before "Add custom exercise" was tapped, not the created name.
  int _pickerGeneration = 0;

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
    );
    if (picked != null) setState(() => _selectedDate = picked);
  }

  /// Saves the PR (#249). Three things can come first or after:
  ///
  /// - A lift that never was a PR (the lifter had already done more by that
  ///   date) isn't saved as one; it's offered as a current max instead.
  /// - A new all-time PR also becomes the current max, unless the lifter set
  ///   their current max themselves, or it's higher: then they're asked, once
  ///   the PR is safely saved.
  /// - An old PR that has since been beaten joins the history and leaves the
  ///   current max alone.
  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final exercise = _selectedExercise;
    if (exercise == null) return;

    final weightKg = _entryUnit == 'lbs' ? lbsToKg(_weight) : _weight;
    final reps = _reps;
    final date = DateTime(_selectedDate.year, _selectedDate.month, _selectedDate.day);
    final notes = _notesController.text.trim();
    final unit = ref.read(unitPreferenceProvider);
    final formula = ref.read(oneRepMaxFormulaProvider);
    final notifier = ref.read(personalBestsProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);

    setState(() { _loading = true; _error = null; });
    try {
      final entries = [
        for (final e in await ref.read(personalBestsProvider.future))
          if (e.exerciseId == exercise.id) e,
      ];
      final current = liftMaxes(entries, formula);
      final max = oneRepMaxOf(weightKg, reps, formula);
      // Older than the current max, so it has to say when it took over.
      final today = current != null && current.entry.currentMaxDate.isAfter(date) ? DateTime.now() : null;

      Future<String?> save({required MaxKind kind, required bool setsCurrentMax, DateTime? currentMaxOn}) =>
          notifier.addPr(
            exerciseId: exercise.id,
            weightKg: weightKg,
            reps: reps,
            date: date,
            notes: notes.isEmpty ? null : notes,
            kind: kind,
            setsCurrentMax: setsCurrentMax,
            currentMaxOn: currentMaxOn,
          );

      final standing = prOn(date, entries);
      if (standing != null && !beatsPr(weightKg, reps, standing)) {
        final best = 'Your best by ${formatDate(date)} was ${liftLabel(standing.weightKg, standing.reps, unit)}.';
        if (max == null) {
          setState(() => _error = "$best This isn't a PR.");
          return;
        }
        if (!mounted) return;
        final asMax = await showConfirmDialog(
          context,
          title: "This isn't a PR",
          message: '$best Set your current max from ${liftLabel(weightKg, reps, unit)} instead? '
              'Your percentage sets follow it.',
          confirmLabel: 'Set current max',
          destructive: false,
        );
        if (!asMax) return;
        await save(kind: MaxKind.current, setsCurrentMax: true, currentMaxOn: today);
        if (mounted) context.pop();
        return;
      }

      final allTime = beatsPr(weightKg, reps, allTimePr(entries));
      if (current == null || !allTime || max == null) {
        await save(kind: MaxKind.record, setsCurrentMax: current == null);
        if (mounted) context.pop();
        return;
      }
      final ask = (current.entry.kind != MaxKind.record && !current.isPr) || max.kg < current.max.kg;
      final id = await save(
        kind: MaxKind.record,
        setsCurrentMax: !ask,
        currentMaxOn: ask ? null : today,
      );
      if (ask && id != null && mounted) {
        final use = await showUseAsCurrentMaxSheet(
          context,
          weightKg: weightKg,
          reps: reps,
          date: date,
          max: max,
          current: current,
          unit: unit,
        );
        if (use) {
          try {
            await notifier.useAsCurrentMax(id);
          } catch (_) {
            // The PR itself is saved, so don't leave the form offering to
            // save it again.
            messenger.showSnackBar(
              const SnackBar(content: Text("PR saved, but your current max wasn't changed. Update it from PR history.")),
            );
          }
        }
      }
      if (mounted) context.pop();
    } catch (_) {
      if (mounted) setState(() => _error = "Couldn't save. Check your connection and try again.");
    } finally {
      if (mounted) setState(() { _loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final exercises = ref.watch(exercisesProvider).asData?.value ?? [];

    // Resolve widget.exerciseId against the loaded list exactly once. This
    // mutates state directly rather than via setState: it runs synchronously
    // within this same build() call, so the values are already in effect for
    // the widget tree built below. If exercisesProvider is still loading on
    // first build, this simply re-runs (still guarded by _prefilledFromArg)
    // on the rebuild that ref.watch triggers once data arrives.
    if (!_prefilledFromArg) {
      if (widget.exerciseId == null) {
        _prefilledFromArg = true;
      } else if (exercises.isNotEmpty) {
        for (final e in exercises) {
          if (e.id == widget.exerciseId) {
            _selectedExercise = e;
            break;
          }
        }
        _prefilledFromArg = true;
      }
    }

    final preference = ref.watch(unitPreferenceProvider);
    final colorScheme = Theme.of(context).colorScheme;
    final formula = ref.watch(oneRepMaxFormulaProvider);
    // Estimate in kg, the same conversion _submit does, because formatWeight
    // converts *out of* kg — handing it a value already in the entry unit
    // double-converts it (441 lbs would render as 1000 lbs).
    final entryWeightKg = _entryUnit == 'lbs' ? lbsToKg(_weight) : _weight;
    final estimatedOneRepMaxKg = _weight > 0 && _reps > 1
        ? estimateOneRepMaxKg(
            weightKg: entryWeightKg, reps: _reps, formula: formula)
        : null;
    final tokens = Theme.of(context).extension<NomorexTokens>();
    final overline = tokens?.eyebrow;

    return Scaffold(
      appBar: AppBar(title: const Text('New personal best')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Exercise picker
                    ExercisePicker(
                      key: ValueKey((_prefilledFromArg, _pickerGeneration)),
                      exercises: exercises,
                      selected: _selectedExercise,
                      onSelected: (ex) => setState(() => _selectedExercise = ex),
                      onAddCustom: (name) async {
                        final newEx = await ref.read(exercisesProvider.notifier).addCustomExercise(name);
                        if (!mounted) return;
                        setState(() {
                          _selectedExercise = newEx;
                          _pickerGeneration++;
                        });
                      },
                    ),
                    // Opened from PR history: say where the numbers came
                    // from, so they read as the PR to beat, not defaults.
                    if (widget.initialWeightKg != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Filled in from your all-time PR: '
                        '${formatWeightForPreference(widget.initialWeightKg!, preference)}'
                        '${widget.initialReps == null ? '' : ' × ${widget.initialReps == 1 ? '1 rep' : '${widget.initialReps} reps'}'}',
                        key: const Key('add_pr_prefilled'),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: tokens?.palette.fg2),
                      ),
                    ],
                    const SizedBox(height: 20),
                    // Weight header (label + unit toggle) sits above the
                    // stepper, not inline with it — inline would give
                    // the weight and reps steppers different available
                    // widths (only weight shares its row with the unit
                    // toggle), so their -/value/+ clusters wouldn't
                    // line up between rows.
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Weight ($_entryUnit)'.toUpperCase(), style: overline),
                        UnitToggle(
                          preference: preference,
                          value: _entryUnit,
                          onChanged: (newUnit) => setState(() {
                            if (newUnit == _entryUnit) return;
                            _weight = newUnit == 'lbs' ? kgToLbs(_weight) : lbsToKg(_weight);
                            _entryUnit = newUnit;
                          }),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    NumberStepperField(
                      key: const Key('add_pr_weight'),
                      label: '',
                      value: _weight,
                      min: 0,
                      step: _entryUnit == 'lbs' ? 5 : 2.5,
                      decimals: _entryUnit == 'lbs' ? 0 : 1,
                      onChanged: (v) => setState(() => _weight = v),
                      valueTextStyle: tokens?.stepperValue,
                      valueDecoration: tokens?.stepperValueDecoration,
                      decrementButtonStyle: tokens?.stepperDecrementStyle,
                      incrementButtonStyle: tokens?.stepperIncrementStyle,
                    ),
                    const SizedBox(height: 20),
                    // Reps
                    Text('Reps'.toUpperCase(), style: overline),
                    const SizedBox(height: 8),
                    NumberStepperField(
                      key: const Key('add_pr_reps'),
                      label: '',
                      value: _reps.toDouble(),
                      min: 1,
                      step: 1,
                      decimals: 0,
                      onChanged: (v) => setState(() => _reps = v.round()),
                      valueTextStyle: tokens?.stepperValue,
                      valueDecoration: tokens?.stepperValueDecoration,
                      decrementButtonStyle: tokens?.stepperDecrementStyle,
                      incrementButtonStyle: tokens?.stepperIncrementStyle,
                    ),
                    // Nothing to show on a single — every formula returns the
                    // lifted weight itself at 1 rep — or past the range where
                    // the formulas mean anything.
                    if (estimatedOneRepMaxKg != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        'Estimated 1RM ${formatWeight(estimatedOneRepMaxKg, _entryUnit)} '
                        '(${oneRepMaxFormulaLabel(formula)})',
                        key: const Key('add_pr_estimated_1rm'),
                        textAlign: TextAlign.right,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: tokens?.info,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    // Date
                    InkWell(
                      onTap: _pickDate,
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'Date',
                          suffixIcon: Icon(Icons.calendar_today_outlined),
                        ),
                        child: Text(formatDate(_selectedDate)),
                      ),
                    ),
                    const SizedBox(height: 20),
                    // Notes
                    TextFormField(
                      controller: _notesController,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        labelText: 'Notes (optional)',
                      ),
                      minLines: 3,
                      maxLines: 3,
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _error!,
                        style: TextStyle(color: colorScheme.error),
                      ),
                    ],
                    const SizedBox(height: 24),
                    FilledButton(
                      key: const Key('add_pr_submit'),
                      // The database refuses a 0 kg PR (personal_bests_weight_kg_check),
                      // so don't offer to save one.
                      onPressed: (_loading || _selectedExercise == null || _weight <= 0)
                          ? null
                          : _submit,
                      child: _loading
                          ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Text('Save personal best'),
                    ),
                    const SizedBox(height: 24),
                    InfoPanel(
                      key: const Key('add_pr_tips'),
                      title: 'HOW PRS WORK',
                      children: [
                        Text(
                          "Enter the heaviest weight you've lifted on "
                          '${_selectedExercise?.name ?? 'the selected exercise'}, even if it was years ago.',
                        ),
                        const Text(
                          'A new all-time PR becomes your current max too, the number your percentage sets '
                          'are worked out from. You can lower that any time from PR history.',
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
