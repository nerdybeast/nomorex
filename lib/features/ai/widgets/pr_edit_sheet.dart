import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../shared/widgets/number_stepper_field.dart';
import '../../../shared/widgets/responsive_layout.dart';
import '../../../shared/widgets/unit_toggle.dart';
import '../models/ai_import_result.dart';
import '../models/pr_import_result.dart';
import 'exercise_fix_dialog.dart';

/// Fixes one imported PR (#251): its exercise, weight, unit, reps and date.
/// A bottom sheet on a phone, a dialog wider. Returns [edit] with the changes,
/// or null when dismissed. [unit] (`kg` or `lb`) is what a weight with no unit
/// starts in; it's only kept if the lifter changes the weight or the unit, so
/// opening the sheet doesn't answer the question for them.
Future<PrEdit?> showPrEditSheet(
  BuildContext context, {
  required ReviewedPr pr,
  required PrEdit? edit,
  required String unit,
  required DateTime today,
}) {
  final body = _PrEditBody(pr: pr, edit: edit ?? const PrEdit(), unit: unit, today: today);
  return isMobile(context)
      ? showModalBottomSheet<PrEdit>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          showDragHandle: true,
          builder: (ctx) => Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
            child: body,
          ),
        )
      : showDialog<PrEdit>(
          context: context,
          builder: (ctx) => Dialog(
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Padding(padding: const EdgeInsets.only(top: 20), child: body),
            ),
          ),
        );
}

/// The app's date picker for a PR: any day up to [today].
Future<DateTime?> pickPrDate(BuildContext context, {required DateTime today, DateTime? initial}) {
  final last = DateTime(today.year, today.month, today.day);
  final first = DateTime(1950);
  final start = initial == null || initial.isAfter(last) || initial.isBefore(first) ? last : initial;
  return showDatePicker(context: context, initialDate: start, firstDate: first, lastDate: last);
}

class _PrEditBody extends ConsumerStatefulWidget {
  const _PrEditBody({required this.pr, required this.edit, required this.unit, required this.today});

  final ReviewedPr pr;
  final PrEdit edit;
  final String unit;
  final DateTime today;

  @override
  ConsumerState<_PrEditBody> createState() => _PrEditBodyState();
}

class _PrEditBodyState extends ConsumerState<_PrEditBody> {
  late ExerciseFix? _exercise = widget.edit.exercise;
  late double _weight = widget.edit.weight ?? widget.pr.source.weight;
  late String _unit = widget.edit.unit ?? widget.pr.source.unit ?? widget.unit;
  late int _reps = widget.pr.reps;
  late DateTime? _date = widget.edit.date;
  bool _weightTouched = false;

  Future<void> _pickExercise() async {
    final fix = await showDialog<ExerciseFix>(
      context: context,
      builder: (_) => ExerciseFixDialog(name: widget.pr.source.name),
    );
    if (fix != null && mounted) setState(() => _exercise = fix);
  }

  Future<void> _pickDate() async {
    final picked = await pickPrDate(context, today: widget.today, initial: _date ?? widget.pr.date);
    if (picked != null && mounted) setState(() => _date = picked);
  }

  void _done() => Navigator.pop(
    context,
    PrEdit(
      exercise: _exercise,
      weight: _weightTouched ? _weight : widget.edit.weight,
      unit: _weightTouched ? _unit : widget.edit.unit,
      reps: _reps,
      date: _date,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    final source = widget.pr.source;
    final name = switch (_exercise) {
      UseExistingExercise(:final exercise) => exercise.name,
      CreateCustomExercise(:final name) => name,
      null => widget.pr.name,
    };
    final date = _date ?? widget.pr.date;
    final dateLabel = date != null
        ? formatDate(date)
        : widget.pr.dateState == PrDateState.ambiguous
        ? '${source.dateText} (which date?)'
        : 'Today, ${formatDate(widget.today)}';
    final lbs = _unit == 'lb';

    final weight = NumberStepperField(
      key: const Key('pr_edit_weight'),
      label: 'Weight (${lbs ? 'lbs' : 'kg'})',
      value: _weight,
      min: 0,
      step: lbs ? 5 : 2.5,
      decimals: lbs ? 1 : 2,
      onChanged: (v) => setState(() {
        _weight = v;
        _weightTouched = true;
      }),
      valueTextStyle: tokens.stepperValue,
      valueDecoration: tokens.stepperValueDecoration,
      decrementButtonStyle: tokens.stepperDecrementStyle,
      incrementButtonStyle: tokens.stepperIncrementStyle,
    );
    final reps = NumberStepperField(
      key: const Key('pr_edit_reps'),
      label: 'Reps',
      value: _reps.toDouble(),
      min: 1,
      max: 100,
      step: 1,
      decimals: 0,
      onChanged: (v) => setState(() => _reps = v.round()),
      valueTextStyle: tokens.stepperValue,
      valueDecoration: tokens.stepperValueDecoration,
      decrementButtonStyle: tokens.stepperDecrementStyle,
      incrementButtonStyle: tokens.stepperIncrementStyle,
    );

    return SingleChildScrollView(
      key: const Key('pr_edit_sheet'),
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Edit PR', style: theme.textTheme.titleLarge),
          if (source.text case final text?) ...[
            const SizedBox(height: 4),
            Text('Your file says “$text”', style: tokens.bodySmall),
          ],
          const SizedBox(height: 16),
          _PickField(
            key: const Key('pr_edit_exercise'),
            label: 'Exercise',
            value: name,
            icon: Icons.chevron_right,
            onTap: _pickExercise,
          ),
          const SizedBox(height: 8),
          // Corrects what the number is in, so the number stays as it is.
          Align(
            alignment: Alignment.centerRight,
            child: UnitToggle(
              preference: 'both',
              value: lbs ? 'lbs' : 'kg',
              onChanged: (to) => setState(() {
                _unit = to == 'lbs' ? 'lb' : 'kg';
                _weightTouched = true;
              }),
            ),
          ),
          const SizedBox(height: 8),
          weight,
          const SizedBox(height: 12),
          reps,
          const SizedBox(height: 16),
          _PickField(
            key: const Key('pr_edit_date'),
            label: 'Date',
            value: dateLabel,
            icon: Icons.calendar_today_outlined,
            onTap: _pickDate,
          ),
          const SizedBox(height: 20),
          FilledButton(
            key: const Key('pr_edit_done'),
            // The database refuses a 0 kg entry (personal_bests_weight_kg_check).
            onPressed: _weight > 0 ? _done : null,
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }
}

/// A field whose value is picked elsewhere (a dialog, the date picker).
class _PickField extends StatelessWidget {
  const _PickField({super.key, required this.label, required this.value, required this.icon, required this.onTap});

  final String label;
  final String value;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(NomorexSizes.radiusMd),
        child: InputDecorator(
          decoration: InputDecoration(labelText: label, suffixIcon: Icon(icon, size: 20)),
          child: Text(value, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ),
    ),
  );
}
