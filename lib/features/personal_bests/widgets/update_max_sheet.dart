import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/one_rep_max_formula.dart';
import '../../../core/utils/weight_converter.dart';
import '../../../shared/widgets/number_stepper_field.dart';
import '../../../shared/widgets/responsive_layout.dart';
import '../../../shared/widgets/unit_toggle.dart';
import '../../profile/providers/profile_provider.dart';
import '../models/personal_best.dart';
import '../utils/lift_labels.dart';
import '../utils/pr_records.dart';
import '../providers/personal_bests_provider.dart';

/// The percentage the sheet previews, as a program would prescribe it.
const double _kPreviewPercent = 80;

/// "Update current max" (#231): weight × reps as of today, saved as a
/// [MaxKind.current] entry. Starts from [from] (the lift's current max entry)
/// when there is one, or from [pr] when that's only an estimate: what's typed
/// here counts as lifted, and an estimate wasn't. A weight that beats [pr], the
/// lift's all-time PR, says so as it's entered, because it goes in the PR
/// history too (#249). A bottom sheet on a phone, a dialog wider. Returns true
/// once saved, with Undo in a snackbar; a failure stays in the sheet.
Future<bool> showUpdateMaxSheet(
  BuildContext context, {
  required String exerciseId,
  required String exerciseName,
  PersonalBest? from,
  PersonalBest? pr,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  final start = from == null || from.isLifted ? from : pr;
  String? savedId;
  final saved = await _showMaxSheet(
    context,
    _UpdateMaxBody(
      title: 'Update current max',
      subtitle: "$exerciseName · a weight you've lifted recently, not a guess",
      saveLabel: 'Save current max',
      initialKg: start?.weightKg,
      initialReps: start?.reps ?? 1,
      pr: pr,
      showPrNote: true,
      persist: (ref, kg, reps) async => savedId = await ref.read(personalBestsProvider.notifier).addPr(
            exerciseId: exerciseId,
            weightKg: kg,
            reps: reps,
            date: DateTime.now(),
            kind: MaxKind.current,
          ),
    ),
  );
  if (saved == null) return false;
  final unit = container.read(unitPreferenceProvider);
  final isPr = beatsPr(saved.weightKg, saved.reps, pr);
  final id = savedId;
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        isPr
            ? 'Current max updated. ${liftLabel(saved.weightKg, saved.reps, unit)} is your new all-time PR.'
            : 'Current max updated',
      ),
      persist: false,
      action: id == null
          ? null
          : SnackBarAction(
              label: 'Undo',
              onPressed: () async {
                try {
                  await container.read(personalBestsProvider.notifier).deletePr(id);
                } catch (_) {
                  messenger.showSnackBar(
                    const SnackBar(content: Text("Couldn't undo. Check your connection and try again.")),
                  );
                }
              },
            ),
    ),
  );
  return true;
}

/// The same sheet, returning the weight × reps entered instead of saving them,
/// for a caller that saves later (the program-start check-in, #232). Null when
/// dismissed. [pr] is the lift's all-time PR: what's entered counts as lifted,
/// so the sheet starts no higher than it and says when it's beaten.
Future<({double weightKg, int reps})?> showMaxEntrySheet(
  BuildContext context, {
  required String title,
  required String subtitle,
  required String doneLabel,
  double? initialKg,
  int initialReps = 1,
  PersonalBest? pr,
}) =>
    _showMaxSheet(
      context,
      _UpdateMaxBody(
        title: title,
        subtitle: subtitle,
        saveLabel: doneLabel,
        initialKg: initialKg != null && pr != null && initialKg > pr.weightKg ? pr.weightKg : initialKg,
        initialReps: initialReps,
        pr: pr,
        showPrNote: pr != null,
      ),
    );

Future<({double weightKg, int reps})?> _showMaxSheet(BuildContext context, Widget body) => isMobile(context)
    ? showModalBottomSheet<({double weightKg, int reps})>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (ctx) => Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
          child: body,
        ),
      )
    : showDialog<({double weightKg, int reps})>(
        context: context,
        builder: (ctx) => Dialog(
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: body),
        ),
      );

class _UpdateMaxBody extends ConsumerStatefulWidget {
  const _UpdateMaxBody({
    required this.title,
    required this.subtitle,
    required this.saveLabel,
    this.initialKg,
    this.initialReps = 1,
    this.pr,
    this.showPrNote = false,
    this.persist,
  });

  final String title;
  final String subtitle;
  final String saveLabel;
  final double? initialKg;
  final int initialReps;

  /// The lift's all-time PR, null when it has none.
  final PersonalBest? pr;

  /// Says whether what's entered is a new all-time PR.
  final bool showPrNote;

  /// Saves the entry before the sheet closes; a failure stays in the sheet.
  /// Without it the sheet just returns what was entered.
  final Future<void> Function(WidgetRef ref, double kg, int reps)? persist;

  @override
  ConsumerState<_UpdateMaxBody> createState() => _UpdateMaxBodyState();
}

class _UpdateMaxBodyState extends ConsumerState<_UpdateMaxBody> {
  late String _unit;
  double _weight = 0;
  int _reps = 1;
  // The exact kg behind the weight while it's the starting value or carried
  // across a unit switch, so 140 kg shown as 309 lbs saves as 140.
  double? _exactKg;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final preference = ref.read(unitPreferenceProvider);
    _unit = preference == 'both' ? 'kg' : preference;
    _reps = widget.initialReps;
    if (widget.initialKg case final kg?) {
      _exactKg = kg;
      _weight = _toDisplay(kg);
    }
  }

  double _toDisplay(double kg) {
    final v = _unit == 'lbs' ? kgToLbs(kg) : kg;
    return (v * 10).roundToDouble() / 10;
  }

  double get _weightKg => _exactKg ?? (_unit == 'lbs' ? lbsToKg(_weight) : _weight);

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final kg = _weightKg;
    try {
      await widget.persist?.call(ref, kg, _reps);
      if (mounted) Navigator.pop(context, (weightKg: kg, reps: _reps));
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = "Couldn't save your current max. Check your connection and try again.";
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    final palette = tokens.palette;
    final preference = ref.watch(unitPreferenceProvider);
    final formula = ref.watch(oneRepMaxFormulaProvider);
    final weightKg = _weightKg;
    final maxKg = _weight <= 0
        ? null
        : (_reps == 1 ? weightKg : estimateOneRepMaxKg(weightKg: weightKg, reps: _reps, formula: formula));
    final estimated = _reps > 1;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(widget.title, style: theme.textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(
            widget.subtitle,
            style: theme.textTheme.bodySmall?.copyWith(color: palette.fg2),
          ),
          const SizedBox(height: 20),
          // The unit switch sits above the steppers, so both rows keep the
          // same width and their -/value/+ line up.
          Align(
            alignment: Alignment.centerRight,
            child: UnitToggle(
              preference: preference,
              value: _unit,
              onChanged: (to) => setState(() {
                if (to == _unit) return;
                final kg = _weightKg;
                _unit = to;
                _exactKg = kg;
                _weight = _toDisplay(kg);
              }),
            ),
          ),
          const SizedBox(height: 8),
          NumberStepperField(
            key: const Key('update_max_weight'),
            label: 'Weight ($_unit)',
            value: _weight,
            min: 0,
            step: _unit == 'lbs' ? 5 : 2.5,
            decimals: _unit == 'lbs' ? 0 : 1,
            onChanged: (v) => setState(() {
              _weight = v;
              _exactKg = null;
            }),
            valueTextStyle: tokens.stepperValue,
            valueDecoration: tokens.stepperValueDecoration,
            decrementButtonStyle: tokens.stepperDecrementStyle,
            incrementButtonStyle: tokens.stepperIncrementStyle,
          ),
          const SizedBox(height: 12),
          NumberStepperField(
            key: const Key('update_max_reps'),
            label: 'Reps',
            value: _reps.toDouble(),
            min: 1,
            max: kMaxEstimableReps.toDouble(),
            step: 1,
            decimals: 0,
            onChanged: (v) => setState(() => _reps = v.round()),
            valueTextStyle: tokens.stepperValue,
            valueDecoration: tokens.stepperValueDecoration,
            decrementButtonStyle: tokens.stepperDecrementStyle,
            incrementButtonStyle: tokens.stepperIncrementStyle,
          ),
          if (maxKg != null) ...[
            const SizedBox(height: 16),
            Container(
              key: const Key('update_max_preview'),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: palette.bg0,
                border: Border.all(color: palette.borderSubtle),
                borderRadius: BorderRadius.circular(NomorexSizes.radiusMd),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (estimated)
                    Text(
                      'Current max ${formatResolvedWeight(maxKg, preference, estimated: true)}',
                      style: theme.textTheme.bodySmall?.copyWith(color: palette.fg2),
                    ),
                  Text.rich(
                    TextSpan(
                      style: theme.textTheme.bodySmall?.copyWith(color: palette.fg2),
                      children: [
                        TextSpan(text: 'Your ${_kPreviewPercent.round()}% sets become '),
                        TextSpan(
                          text: formatResolvedWeight(
                            maxKg * _kPreviewPercent / 100,
                            preference,
                            estimated: estimated,
                          ),
                          style: tokens.weightSm.copyWith(color: palette.info),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (widget.showPrNote && _weight > 0) ...[
            const SizedBox(height: 12),
            _PrNote(weightKg: weightKg, reps: _reps, pr: widget.pr, unit: preference),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error)),
          ],
          const SizedBox(height: 20),
          FilledButton(
            key: const Key('update_max_save'),
            // The database refuses a 0 kg entry (personal_bests_weight_kg_check).
            onPressed: _saving || _weight <= 0 ? null : _save,
            child: _saving
                ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : Text(widget.saveLabel),
          ),
        ],
      ),
    );
  }
}

/// Whether the weight entered is a new all-time PR, said as it changes.
class _PrNote extends StatelessWidget {
  const _PrNote({required this.weightKg, required this.reps, required this.pr, required this.unit});

  final double weightKg;
  final int reps;
  final PersonalBest? pr;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NomorexTokens.of(context);
    final palette = tokens.palette;
    final pr = this.pr;
    if (!beatsPr(weightKg, reps, pr)) {
      return Text(
        'Your all-time PR stays ${liftLabel(pr!.weightKg, pr.reps, unit)}.',
        key: const Key('update_max_keeps_pr'),
        style: tokens.bodySmall,
      );
    }
    return Semantics(
      liveRegion: true,
      child: Row(
        key: const Key('update_max_new_pr'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.emoji_events_outlined, size: 20, color: palette.primaryText),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  pr == null ? "That's your first PR" : "That's a new all-time PR",
                  style: theme.textTheme.titleSmall?.copyWith(color: palette.primaryText),
                ),
                const SizedBox(height: 2),
                Text(
                  pr == null
                      ? 'It starts your PR history too.'
                      : 'It beats ${liftLabel(pr.weightKg, pr.reps, unit)}, so it goes in your PR history too.',
                  style: tokens.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
