import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/distance_converter.dart';
import '../../../core/utils/percent_range.dart';
import '../../../core/utils/rpe.dart';
import '../../../shared/widgets/rpe_info_sheet.dart';
import '../../../core/utils/set_time_format.dart';
import '../../../shared/models/set_measure.dart';
import '../../../core/utils/weight_converter.dart';
import '../../../shared/models/one_rep_max.dart';
import '../../../shared/widgets/number_stepper_field.dart';
import '../../../shared/widgets/responsive_layout.dart';
import '../../../shared/widgets/set_pr_link.dart';
import '../../../shared/widgets/unit_toggle.dart';
import '../../../shared/widgets/summary_card.dart' show pluralize;
import '../../programs/utils/program_day_brief.dart' show repsNumber;
import '../models/workout_set.dart';
import '../utils/set_resolver.dart';
import '../utils/set_result.dart';
import '../utils/set_target.dart';
import '../providers/workout_detail_provider.dart';
import '../../profile/providers/profile_provider.dart';

/// A set read the way a lifter loads the bar. The main line is reps by load,
/// "3 × 165 lbs / 75 kg", the thing to read first; the second line is the
/// prescription it came from, "75% of 1RM · RPE 8", small.
///
/// A load resolved from a %1RM is `info` blue (the viewer's own or estimated
/// 1RM; on another user's workout it's still the viewer's), a fixed load is
/// `fg-1`. An open-load set reads "3 × choose load". A set measured in time,
/// distance or calories leads with that instead of reps, "40 m @ 32 kg", and
/// a set with no load at all is just its target, "15 cal". A set that asks
/// for a score says so first on the second line, "for time". A percentage set with no
/// 1RM to resolve against reads "3 × 75%", and its second line offers the
/// [SetPrLink] shortcut. A done set dims its reps to `fg-2`, never struck
/// through; the load stays readable. A skipped set dims the whole line to
/// `fg-3`.
class SetPrescriptionLines extends ConsumerWidget {
  const SetPrescriptionLines({
    super.key,
    required this.set,
    required this.oneRepMax,
    required this.basisExerciseId,
    required this.basisExerciseName,
    required this.unit,
    this.exerciseDistanceUnit,
    this.done = false,
    this.skipped = false,
    this.leading,
    this.trailing,
  });

  final WorkoutSet set;
  final OneRepMax? oneRepMax;

  /// The lift a percentage resolves against, and its name for [SetPrLink].
  final String basisExerciseId;
  final String basisExerciseName;
  final String unit;

  /// The distance unit the exercise pins (an erg), or null to show distances
  /// in the lifter's own ([distanceUnitFor]).
  final DistanceUnit? exerciseDistanceUnit;
  final bool done;
  final bool skipped;

  /// Sits before the main line, centered on it (the set's number badge);
  /// the second line indents by [leadingWidth] to stay under the main line.
  final Widget? leading;
  static const leadingWidth = 44.0;

  /// The log chip on a live session: at the end of the second line on a
  /// phone, at the end of the main line when there's room.
  final Widget? trailing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final distanceUnit = distanceUnitFor(exerciseDistanceUnit, ref.watch(distanceUnitProvider), setUnit: set.distanceUnit);
    final tokens = NomorexTokens.of(context);
    final palette = tokens.palette;
    final repsStyle = tokens.stat.copyWith(color: skipped ? palette.fg3 : (done ? palette.fg2 : palette.fg1));
    final reps = repsNumber(set.targetReps, set.targetRepsMax);
    final isReps = set.measure.isReps;
    // What the set asks for before its load: "3" (read "3 × load"), or "40 m"
    // (read "40 m @ load").
    final target = setTarget(
      measure: set.measure,
      targetReps: set.targetReps,
      targetRepsMax: set.targetRepsMax,
      targetAmount: set.targetAmount,
      targetAmountMax: set.targetAmountMax,
      distanceUnit: distanceUnit,
    );
    final score = set.scoreMeasure?.scoreLabel;
    final rpe = formatRpeTarget(set.rpeMin, set.rpeMax);
    final isPct = set.weightMode == 'percentage';
    final pct = formatPercentTarget(set.percentage, set.percentageMax);
    // "75% of 1RM", or "75% of Clean & Jerk" when the set is programmed
    // against a different lift, so the load doesn't look wrong for the
    // exercise it's filed under.
    final basisLabel = set.basisExerciseId != null ? 'of $basisExerciseName' : 'of 1RM';

    final resolved = resolveSetWeightRangeKg(
      weightMode: set.weightMode,
      percentage: set.percentage,
      percentageMax: set.percentageMax,
      absoluteWeightKg: set.absoluteWeightKg,
      oneRepMaxKg: oneRepMax?.kg,
    );

    InlineSpan? load;
    final List<InlineSpan> detail;
    if (isNoLoad(set.weightMode)) {
      // Nothing to load: the target is the whole line ("15 cal", "50 reps").
      load = null;
      detail = [if (rpe != null) TextSpan(text: rpe)];
    } else if (isOpenLoad(set.weightMode)) {
      load = TextSpan(text: kOpenLoadLabel, style: tokens.stat.copyWith(color: palette.fg3, fontWeight: FontWeight.w500));
      detail = [if (rpe != null) TextSpan(text: rpe)];
    } else if (isPct && resolved == null) {
      // Nothing to resolve against: the percentage stands in for the load,
      // and the second line offers the PR that would resolve it.
      load = TextSpan(text: pct, style: repsStyle);
      final linkStyle = tokens.bodySmall;
      // "No 1RM yet · set PR", or "of Clean & Jerk · set PR" when the basis is
      // another lift, so the line names what's missing.
      detail = [
        TextSpan(text: set.basisExerciseId != null ? '$basisLabel · ' : 'No 1RM yet · '),
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: SetPrLink(exerciseId: basisExerciseId, exerciseName: basisExerciseName, style: linkStyle),
        ),
        if (rpe != null) TextSpan(text: ' · $rpe'),
      ];
    } else if (isPct) {
      load = TextSpan(
        text: formatResolvedWeightRange(resolved!.low, resolved.high, unit, estimated: oneRepMax?.isEstimated ?? false),
        style: tokens.weightLg.copyWith(color: skipped ? palette.fg3 : palette.info),
      );
      detail = [TextSpan(text: [('$pct $basisLabel'), ?rpe].join(' · '))];
    } else {
      load = TextSpan(
        text: formatWeightForPreference(resolved?.low ?? 0, unit),
        style: tokens.weightLg.copyWith(color: skipped ? palette.fg3 : palette.fg1),
      );
      detail = [if (rpe != null) TextSpan(text: rpe)];
    }

    if (score != null) detail.insert(0, TextSpan(text: detail.isEmpty ? score : '$score · '));

    final second = detail.isEmpty
        ? null
        : Text.rich(TextSpan(children: detail), style: tokens.bodySmall, key: ValueKey('set_detail_${set.id}'));

    final main = Text.rich(
      TextSpan(
        children: switch ((isReps, load)) {
          (true, final InlineSpan l) => [TextSpan(text: '$reps × ', style: repsStyle), l],
          (true, null) => [TextSpan(text: '$reps ${set.targetReps == 1 && set.targetRepsMax == null ? 'rep' : 'reps'}', style: repsStyle)],
          (false, final InlineSpan l) => [TextSpan(text: '$target @ ', style: repsStyle), l],
          (false, null) => [TextSpan(text: target, style: repsStyle)],
        },
      ),
      key: ValueKey('set_main_${set.id}'),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        // On a phone the main line keeps the full width and the trailing
        // chip sits at the end of the second line; with room to spare it
        // ends the main line instead, so the row stays two lines tall.
        final wide = constraints.maxWidth >= 520;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                if (leading != null) SizedBox(width: leadingWidth, child: Align(alignment: Alignment.centerLeft, child: leading)),
                Expanded(child: main),
                if (wide && trailing != null) ...[const SizedBox(width: 12), trailing!],
              ],
            ),
            if (second != null || (!wide && trailing != null))
              Padding(
                padding: EdgeInsets.only(top: 2, left: leading != null ? leadingWidth : 0),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(child: second ?? const SizedBox.shrink()),
                    if (!wide && trailing != null) ...[const SizedBox(width: 8), trailing!],
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

/// The unit the log sheet and chips work in: the profile's, with "both"
/// read as kg (the stored unit).
String logUnit(String unit) => unit == 'lbs' ? 'lbs' : 'kg';

/// What was recorded on [set], as its log chip reads it: "Skipped", or for a
/// done set whatever differs from the prescription ("3 × 132 lbs" when the
/// load changed or on an open-load set, "2/3" when the reps fell short, and
/// "RPE 9"). Null for a set not logged yet, and for one done exactly as
/// prescribed. [prescribedKg] is the load the set prescribes
/// ([prescribedWeightKg]).
///
/// A time, distance or calories set reads the same way in its own measure,
/// with its score and anything else recorded after it: "500 m · 1:42",
/// "1:00 · 21 cal", "40 m @ 36 kg". Distances are in [distanceUnit].
String? loggedSummary(
  WorkoutSet set,
  String unit,
  double? prescribedKg, {
  DistanceUnit distanceUnit = DistanceUnit.metric,
}) {
  if (set.isSkipped) return 'Skipped';
  if (!set.isDone) return null;
  final r = setResultOf(set, prescribedKg);
  final reps = r.reps;
  final showLoad = r.weightKg != null && (isOpenLoad(set.weightMode) || r.weightChanged);
  final load = showLoad ? formatWeightForPreference(r.weightKg!, unit) : null;
  final extras = [for (final (m, v) in recordedExtras(set)) formatMeasureValue(m, v, distanceUnit)];
  final String? main;
  if (set.measure.isReps) {
    main = load != null
        ? '${reps ?? '?'} × $load'
        : (r.repsDiffer(set) && reps != null)
            ? (set.targetRepsMax == null ? '$reps/${set.targetReps}' : pluralize(reps, 'rep'))
            : null;
  } else {
    // The amount leads whenever anything else is said, so "1:42" reads as
    // the time for this distance.
    final amount = r.amount == null ? '?' : formatMeasureValue(set.measure, r.amount!, distanceUnit);
    main = load != null
        ? '$amount @ $load'
        : (r.amountDiffers(set) || extras.isNotEmpty)
            ? amount
            : null;
  }
  final parts = <String>[
    ?main,
    ...extras,
    if (r.rpe case final rpe?) 'RPE ${formatRpe(rpe)}',
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}

/// The set's number in its type, where the checkbox used to be: an outlined
/// circle while pending, an orange-tinted one with the number once done, a
/// dashed one when skipped. Decorative; the log chip carries the state for
/// screen readers.
///
/// Focus mode's row of them is larger, shows a check on a done set, and rings
/// the one on screen ([current]).
class SetNumberBadge extends StatelessWidget {
  const SetNumberBadge({
    super.key,
    required this.number,
    required this.status,
    this.dimension = 28,
    this.showCheck = false,
    this.current = false,
  });

  final int number;
  final SetStatus status;
  final double dimension;
  final bool showCheck;
  final bool current;

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    final p = tokens.palette;
    final done = status == SetStatus.done;
    final skipped = status == SetStatus.skipped;
    final color = done ? p.primaryText : (current ? p.fg1 : (skipped ? p.fg3 : p.fg2));
    final text = done && showCheck
        ? Icon(Icons.check, size: 16, color: color)
        : Text('$number', style: (dimension > 28 ? tokens.weightSm : tokens.weightXs).copyWith(color: color));
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: dimension,
        child: skipped && !current
            ? CustomPaint(painter: _DashedCircle(p.borderControl), child: Center(child: text))
            : DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: done ? p.primarySubtle : null,
                  border: current
                      ? Border.all(color: p.fg1, width: 2)
                      : (done ? null : Border.all(color: p.borderDefault)),
                ),
                child: Center(child: text),
              ),
      ),
    );
  }
}

class _DashedCircle extends CustomPainter {
  const _DashedCircle(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final rect = Offset.zero & size;
    const dashes = 12;
    const sweep = 2 * 3.141592653589793 / dashes;
    for (var i = 0; i < dashes; i++) {
      canvas.drawArc(rect.deflate(0.5), i * sweep, sweep * 0.55, false, paint);
    }
  }

  @override
  bool shouldRepaint(_DashedCircle old) => old.color != color;
}

/// The one control on a live set: "Log" until something is recorded,
/// then the result: "Done" (with a check) when it went as prescribed, what
/// differed when it didn't, or "Skipped". It opens [showLogSetSheet]. On a
/// session that isn't live it's plain `fg-2` text, shown only when the set
/// was skipped or differed from the prescription.
class LogSetChip extends StatelessWidget {
  const LogSetChip({
    super.key,
    required this.set,
    required this.unit,
    required this.setLabel,
    required this.prescribedKg,
    required this.onLog,
    this.lastUsedKg,
    this.distanceUnit = DistanceUnit.metric,
  });

  final WorkoutSet set;
  final String unit;

  /// The unit this set's distances read in.
  final DistanceUnit distanceUnit;

  /// How the set is announced in the chip's name, e.g. "Warm-up set 2".
  final String setLabel;

  /// The load the set prescribes, from [prescribedWeightKg].
  final double? prescribedKg;

  /// Where a set with no prescribed load starts, from [lastUsedWeightKg].
  final double? lastUsedKg;

  /// Null when the session isn't live.
  final void Function(LoggedSet result)? onLog;

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    final summary = loggedSummary(set, unit, prescribedKg, distanceUnit: distanceUnit);
    if (onLog == null) {
      if (summary == null) return const SizedBox.shrink();
      return Text(summary, key: ValueKey('set_log_${set.id}'), style: tokens.weightSm.copyWith(color: tokens.fg2));
    }
    final done = set.isDone;
    final label = done ? (summary ?? 'Done') : (set.isSkipped ? 'Skipped' : 'Log');
    final semantics = switch (set.status) {
      SetStatus.pending => 'Log $setLabel',
      SetStatus.skipped => '$setLabel skipped. Edit',
      SetStatus.done => '$setLabel done${summary == null ? ' as prescribed' : ': $summary'}. Edit',
    };
    final mono = done && summary != null;
    return Tooltip(
      message: set.status == SetStatus.pending ? 'Log $setLabel' : 'Edit $setLabel',
      excludeFromSemantics: true,
      child: Semantics(
        key: ValueKey('set_log_${set.id}'),
        // Its own node, so it's announced and activated apart from the set.
        container: true,
        button: true,
        label: semantics,
        excludeSemantics: true,
        child: FilledButton(
          style: tokens.secondaryButtonStyle.copyWith(
            minimumSize: const WidgetStatePropertyAll(Size(0, 32)),
            padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 10)),
            textStyle: WidgetStatePropertyAll(mono ? tokens.weightSm : tokens.buttonSmall),
            foregroundColor: WidgetStatePropertyAll(set.status == SetStatus.pending || set.isSkipped ? tokens.fg2 : tokens.palette.fg1),
            backgroundColor: set.status == SetStatus.pending ? null : const WidgetStatePropertyAll(Colors.transparent),
            // 32px to look at, 48px to hit.
            tapTargetSize: MaterialTapTargetSize.padded,
          ),
          onPressed: () async {
            final result = await showLogSetSheet(
              context,
              set: set,
              unit: unit,
              setLabel: setLabel,
              prescribedKg: prescribedKg,
              lastUsedKg: lastUsedKg,
              distanceUnit: distanceUnit,
            );
            if (result != null) onLog!(result);
          },
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (done) ...[Icon(Icons.check, size: 16, color: tokens.primaryText), const SizedBox(width: 6)],
              Text(label),
            ],
          ),
        ),
      ),
    );
  }
}

/// What the log sheet asks for.
enum LogAction {
  /// Save the values and mark the set done.
  save,

  /// Mark the set skipped.
  skip,

  /// Back to not logged (also un-skips): saved as prescribed at the finish.
  clear,
}

/// What the log sheet hands back. Weights in kg; each measure null when it
/// wasn't recorded.
class LoggedSet {
  const LoggedSet({
    required this.reps,
    required this.rpe,
    this.weightKg,
    this.durationS,
    this.distanceM,
    this.calories,
  }) : action = LogAction.save;

  const LoggedSet.skip()
      : action = LogAction.skip,
        reps = null,
        rpe = null,
        weightKg = null,
        durationS = null,
        distanceM = null,
        calories = null;

  const LoggedSet.cleared()
      : action = LogAction.clear,
        reps = null,
        rpe = null,
        weightKg = null,
        durationS = null,
        distanceM = null,
        calories = null;

  final LogAction action;
  final int? reps;
  final double? rpe;
  final double? weightKg;
  final double? durationS;
  final double? distanceM;
  final double? calories;
}

/// One sheet for everything recorded on a set, starting at the prescription
/// so a set that went to plan is Log then Save: reps (what was logged, else
/// the bottom of the target), the weight used (what was logged, else the
/// prescribed load, else [lastUsedKg], the weight last logged for the
/// exercise; without one an open-load set starts at 0, and a percentage set
/// with no 1RM offers "Add weight"), and an optional RPE. When
/// the weight differs from the prescription it says by how much and offers
/// "Use prescribed". The footer skips the set (or un-skips a skipped one)
/// or saves it ([saveLabel], "Log and next" in focus mode, where saving also
/// moves on). A bottom sheet on a phone, a centered panel wider.
///
/// A time, distance or calories set starts at its amount (what was logged,
/// else the bottom of the target) instead of reps; distances are typed in
/// [distanceUnit], with a switch between m and km (yd and mi), and an
/// untouched value keeps its exact meters. A set that names a score shows
/// its field from the start, at zero, which saves as not recorded. A set
/// that isn't reps × load also offers "Add time / distance / calories". A
/// no-load set has no weight at all.
Future<LoggedSet?> showLogSetSheet(
  BuildContext context, {
  required WorkoutSet set,
  required String unit,
  required String setLabel,
  double? prescribedKg,
  double? lastUsedKg,
  DistanceUnit distanceUnit = DistanceUnit.metric,
  String saveLabel = 'Save',
}) {
  final open = isOpenLoad(set.weightMode);
  final noLoad = isNoLoad(set.weightMode);
  final measure = set.measure;
  final score = set.scoreMeasure;
  final both = unit == 'both';
  // The unit the weight is entered in: the profile's, and switchable with
  // a kg/lbs toggle when it's "both" (never saved back to the profile).
  var u = logUnit(unit);
  double toDisplay(double kg) => u == 'lbs' ? kgToLbs(kg) : kg;
  double toKg(double v) => u == 'lbs' ? lbsToKg(v) : v;
  // Shown with one decimal at most, as the stepper does.
  double round1(double v) => (v * 10).roundToDouble() / 10;

  var reps = (set.actualReps ?? set.targetReps ?? (measure.isReps ? 1 : 0)).toDouble();
  // Reps show on a reps set, one scored for reps, and one that logged them.
  final showReps = measure.isReps || score == SetMeasure.reps || set.actualReps != null;
  // The other measures on screen: the set's own, its score, and anything
  // it already recorded; "Add …" puts more here.
  final shown = <SetMeasure>{
    if (!measure.isReps) measure,
    if (score != null && !score.isReps) score,
    for (final m in SetMeasure.values)
      if (!m.isReps && actualOf(set, m) != null) m,
  };
  // Seconds and calories; a distance has its own draft.
  double start(SetMeasure m) => actualOf(set, m) ?? (m == measure ? (set.targetAmount ?? 0) : 0);
  final amounts = <SetMeasure, double>{
    SetMeasure.time: start(SetMeasure.time),
    SetMeasure.calories: start(SetMeasure.calories),
  };
  final distance = DistanceDraft(
    set.actualDistanceM ?? (measure == SetMeasure.distance ? set.targetAmount : null),
    distanceUnit,
  );
  // Extra measures are for a set that isn't reps × load: a bike is often
  // logged for calories and time.
  final canAddMeasures = !measure.isReps || noLoad;

  final startKg = noLoad ? null : (set.actualWeightKg ?? (open ? null : prescribedKg) ?? lastUsedKg);
  double? weight = startKg == null ? (open ? 0 : null) : round1(toDisplay(startKg));
  // The logged RPE, kept exactly (an 8.5 from an older log stays 8.5)
  // until the lifter picks an answer to the effort question.
  double? rpe = set.actualRpe;
  // Whether the lifter has answered (or cleared) the effort question here.
  var effortTouched = false;
  // Fewer reps than prescribed: the question starts at None.
  bool missed() => measure.isReps && set.targetReps != null && reps < set.targetReps!;
  int? repsLeft() => repsLeftForRpe(rpe) ?? (!effortTouched && missed() ? 0 : null);
  // What Save stores: the answer, else the miss's None (RPE 10).
  double? rpeToSave() => rpe ?? (!effortTouched && missed() ? rpeForRepsLeft(0) : null);
  final hasLog = set.status != SetStatus.pending;

  // The exact kg behind the weight shown while it's the starting value or
  // the prescription or was carried across a unit switch, so 63 kg shown as
  // 139 lbs is saved as 63, not 63.05. Null once the lifter changes it.
  double? exactKg = startKg;

  double? weightKg() {
    final w = weight;
    if (w == null) return null;
    return exactKg ?? toKg(w);
  }

  void switchUnit(String to) {
    if (to == u) return;
    final kg = weightKg();
    u = to;
    // A switch changes how the weight reads, never the weight: keep its
    // exact kg until the lifter changes it in the new unit.
    exactKg = kg;
    if (kg != null) weight = round1(toDisplay(kg));
  }

  Widget content(BuildContext ctx, StateSetter setState) {
    final tokens = NomorexTokens.of(ctx);
    final palette = tokens.palette;
    final inSheet = isMobile(ctx);
    NumberStepperField stepper({
      required Key key,
      required String label,
      required double value,
      required double min,
      double? max,
      required double step,
      required int decimals,
      required ValueChanged<double> onChanged,
      Widget? labelAction,
      String Function(double value)? formatValue,
      double? Function(String text)? parseValue,
      TextInputType? keyboardType,
    }) =>
        NumberStepperField(
          key: key,
          labelAction: labelAction,
          formatValue: formatValue,
          parseValue: parseValue,
          keyboardType: keyboardType,
          label: label,
          value: value,
          min: min,
          max: max,
          step: step,
          decimals: decimals,
          onChanged: onChanged,
          valueTextStyle: tokens.stepperValue,
          valueDecoration: tokens.stepperValueDecoration,
          decrementButtonStyle: tokens.stepperDecrementStyle,
          incrementButtonStyle: tokens.stepperIncrementStyle,
        );

    final loadText = noLoad
        ? null
        : open
            ? kOpenLoadLabel
            : (prescribedKg != null
                ? formatWeightForPreference(prescribedKg, unit)
                : formatPercentTarget(set.percentage, set.percentageMax));
    final String head;
    if (measure.isReps) {
      final r = repsNumber(set.targetReps, set.targetRepsMax);
      head = loadText == null ? '$r reps' : '$r × $loadText';
    } else {
      final t = setTarget(
        measure: measure,
        targetAmount: set.targetAmount,
        targetAmountMax: set.targetAmountMax,
        distanceUnit: distanceUnit,
      );
      head = loadText == null ? t : '$t @ $loadText';
    }
    final prescribedLine = [
      head,
      ?score?.scoreLabel,
      ?formatRpeTarget(set.rpeMin, set.rpeMax),
    ].join(' · ');

    // One measure's field: time as a clock, distance in the unit it's
    // typed in (with the m/km switch), calories as a number. One the lifter
    // added has a remove button.
    Widget measureField(SetMeasure m) {
      final removable = m != measure && m != score;
      final remove = removable
          ? IconButton(
              key: Key('log_set_remove_${m.dbValue}'),
              tooltip: 'Remove ${m.label.toLowerCase()}',
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.close, size: 18, color: palette.fg3),
              onPressed: () => setState(() => shown.remove(m)),
            )
          : null;
      return switch (m) {
        SetMeasure.time => stepper(
            key: const Key('log_set_time'),
            label: 'Time',
            value: amounts[m]!,
            min: 0,
            max: 86400,
            step: 15,
            decimals: 1,
            formatValue: formatSetTime,
            parseValue: parseSetTime,
            keyboardType: TextInputType.datetime,
            onChanged: (v) => setState(() => amounts[m] = v),
            labelAction: remove,
          ),
        SetMeasure.calories => stepper(
            key: const Key('log_set_calories'),
            label: 'Calories',
            value: amounts[m]!,
            min: 0,
            max: 10000,
            step: 1,
            decimals: 0,
            onChanged: (v) => setState(() => amounts[m] = v),
            labelAction: remove,
          ),
        _ => KeyedSubtree(
            key: const Key('log_set_distance'),
            child: stepper(
              // Rebuilt on a unit switch so the field shows the converted
              // value.
              key: ValueKey('log_set_distance_${distance.input.symbol}'),
              label: 'Distance',
              value: distance.value,
              min: 0,
              step: distance.step,
              decimals: distance.input.decimals,
              onChanged: (v) => setState(() => distance.set(v)),
              labelAction: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Just the unit beside the label: the label row also holds
                  // the stepper's name and has no room for more.
                  TextButton.icon(
                    key: const Key('log_set_distance_unit'),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: const Size(0, 32),
                    ),
                    onPressed: () => setState(distance.toggle),
                    icon: const Icon(Icons.swap_horiz, size: 16),
                    label: Tooltip(
                      message: 'Switch to ${distance.other.symbol}',
                      child: Text(distance.input.symbol),
                    ),
                  ),
                  ?remove,
                ],
              ),
            ),
          ),
      };
    }

    // The set's own measure first, then its score, then the rest.
    final order = [
      measure,
      if (score != null && score != measure) score,
      for (final m in SetMeasure.values)
        if (m != measure && m != score) m,
    ];

    final kgNow = weightKg();
    final changed = kgNow != null && prescribedKg != null && (kgNow - prescribedKg).abs() > kSameLoadToleranceKg;
    // Counted in the unit on screen, so 149 → 139 lbs reads "−10 lbs".
    final delta = changed ? weight! - round1(toDisplay(prescribedKg)) : 0.0;
    final deltaText = delta.abs().toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(20, inSheet ? 0 : 12, 4, 0),
          child: Row(
            children: [
              Expanded(child: Text('Log $setLabel', style: Theme.of(ctx).textTheme.titleMedium)),
              if (hasLog && !set.isSkipped)
                TextButton(
                  key: const Key('log_set_clear'),
                  onPressed: () => Navigator.pop(ctx, const LoggedSet.cleared()),
                  child: const Text('Clear log'),
                ),
              IconButton(
                tooltip: 'Close',
                icon: Icon(Icons.close, color: palette.fg2),
                onPressed: () => Navigator.pop(ctx),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
          child: Text.rich(
            TextSpan(children: [
              const TextSpan(text: 'Prescribed  '),
              TextSpan(text: prescribedLine, style: tokens.weightSm.copyWith(color: palette.fg1)),
            ]),
            key: const Key('log_set_prescribed'),
            style: tokens.bodySmall,
          ),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (noLoad)
                  const SizedBox.shrink()
                else if (weight == null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      key: const Key('log_set_add_weight'),
                      onPressed: () => setState(() => weight = 0),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Add weight'),
                    ),
                  )
                else ...[
                  stepper(
                    // Rebuilt on a unit switch so the field shows the
                    // converted value.
                    key: Key('log_set_weight${both ? '_$u' : ''}'),
                    label: both ? 'Weight' : 'Weight ($u)',
                    value: weight!,
                    min: 0,
                    step: u == 'lbs' ? 5.0 : 2.5,
                    decimals: 1,
                    onChanged: (v) => setState(() {
                      if (v == weight) return;
                      weight = v;
                      exactKg = null;
                    }),
                    labelAction: both
                        ? Padding(
                            padding: const EdgeInsets.only(left: 8),
                            child: UnitToggle(
                              key: const Key('log_set_unit'),
                              preference: unit,
                              value: u,
                              onChanged: (to) => setState(() => switchUnit(to)),
                            ),
                          )
                        : null,
                  ),
                  if (both && kgNow != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        '= ${formatWeight(kgNow, u == 'lbs' ? 'kg' : 'lbs')}',
                        key: const Key('log_set_weight_other_unit'),
                        textAlign: TextAlign.end,
                        style: tokens.weightSm.copyWith(color: palette.fg2),
                      ),
                    ),
                  if (changed)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${delta > 0 ? '+' : '−'}$deltaText $u from prescribed',
                              key: const Key('log_set_weight_delta'),
                              style: tokens.bodySmall,
                            ),
                          ),
                          TextButton.icon(
                            key: const Key('log_set_use_prescribed'),
                            onPressed: () => setState(() {
                              weight = round1(toDisplay(prescribedKg));
                              exactKg = prescribedKg;
                            }),
                            icon: const Icon(Icons.undo, size: 16),
                            label: const Text('Use prescribed'),
                          ),
                        ],
                      ),
                    ),
                ],
                for (final m in order)
                  if (m.isReps ? showReps : shown.contains(m)) ...[
                    const SizedBox(height: 16),
                    if (m.isReps)
                      stepper(
                        key: const Key('log_set_reps'),
                        label: 'Reps',
                        value: reps,
                        min: 0,
                        step: 1,
                        decimals: 0,
                        onChanged: (v) => setState(() => reps = v),
                      )
                    else
                      measureField(m),
                  ],
                if (canAddMeasures)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Wrap(
                      spacing: 4,
                      children: [
                        for (final m in const [SetMeasure.time, SetMeasure.distance, SetMeasure.calories])
                          if (!shown.contains(m))
                            TextButton.icon(
                              key: Key('log_set_add_${m.dbValue}'),
                              onPressed: () => setState(() => shown.add(m)),
                              icon: const Icon(Icons.add, size: 18),
                              label: Text('Add ${m.label.toLowerCase()}'),
                            ),
                      ],
                    ),
                  ),
                const SizedBox(height: 20),
                _EffortQuestion(
                  repsLeft: repsLeft(),
                  missed: effortTouched ? false : (rpe == null && missed()),
                  onChanged: (left) => setState(() {
                    effortTouched = true;
                    rpe = left == null ? null : rpeForRepsLeft(left);
                  }),
                ),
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
            child: Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    key: Key(set.isSkipped ? 'log_set_unskip' : 'log_set_skip'),
                    style: tokens.secondaryButtonStyle,
                    onPressed: () => Navigator.pop(ctx, set.isSkipped ? const LoggedSet.cleared() : const LoggedSet.skip()),
                    icon: Icon(set.isSkipped ? Icons.undo : Icons.skip_next_outlined, size: 18),
                    label: Text(set.isSkipped ? 'Un-skip' : 'Skip set'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    key: const Key('log_set_save'),
                    onPressed: () {
                      // The set's own amount is saved as entered; a score or
                      // added measure left at zero wasn't recorded.
                      double? kept(SetMeasure m, double v) =>
                          !shown.contains(m) ? null : (m == measure || v > 0 ? v : null);
                      Navigator.pop(
                        ctx,
                        LoggedSet(
                          reps: !showReps ? null : (measure.isReps || reps > 0 ? reps.round() : null),
                          rpe: rpeToSave(),
                          weightKg: weightKg(),
                          durationS: kept(SetMeasure.time, amounts[SetMeasure.time]!),
                          distanceM: kept(SetMeasure.distance, distance.meters),
                          calories: kept(SetMeasure.calories, amounts[SetMeasure.calories]!),
                        ),
                      );
                    },
                    child: Text(saveLabel),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  if (isMobile(context)) {
    return showModalBottomSheet<LoggedSet>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: StatefulBuilder(builder: content),
      ),
    );
  }
  return showDialog<LoggedSet>(
    context: context,
    builder: (ctx) => Dialog(
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: StatefulBuilder(builder: content)),
    ),
  );
}

/// Saves what the log sheet handed back through [notifier]: logs, skips or
/// clears the set.
Future<void> applyLoggedSet(WorkoutDetailNotifier notifier, String setId, LoggedSet logged) => switch (logged.action) {
      LogAction.save => notifier.logSet(
          setId,
          reps: logged.reps,
          rpe: logged.rpe,
          weightKg: logged.weightKg,
          durationS: logged.durationS,
          distanceM: logged.distanceM,
          calories: logged.calories,
        ),
      LogAction.skip => notifier.skipSet(setId),
      LogAction.clear => notifier.clearSetLog(setId),
    };

/// "How many more could you have done?" (#233): None · 1 · 2 · 3+, optional,
/// with an info icon that opens [showRpeInfoSheet]. The question is in plain
/// words; the line beneath names the RPE each answer stands for, so lifters
/// learn the scale. [missed] says the None shown came from logging fewer
/// reps than prescribed rather than from the lifter.
class _EffortQuestion extends StatelessWidget {
  const _EffortQuestion({required this.repsLeft, required this.missed, required this.onChanged});

  final int? repsLeft;
  final bool missed;

  /// The reps left chosen, or null when cleared.
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    final palette = tokens.palette;
    final theme = Theme.of(context);
    final left = repsLeft;
    final line = left == null
        ? "Optional. Leave it blank if you'd rather not say."
        : missed && left == 0
            ? 'You got fewer reps than prescribed, so this starts at None · RPE 10'
            : repsLeftLine(left);
    return Column(
      key: const Key('log_set_effort'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Flexible(child: Text('How many more could you have done?', style: theme.textTheme.titleSmall)),
            IconButton(
              key: const Key('log_set_rpe_info'),
              tooltip: 'What is RPE?',
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.info_outline, size: 18, color: palette.fg2),
              onPressed: () => showRpeInfoSheet(context),
            ),
          ],
        ),
        const SizedBox(height: 4),
        SegmentedButton<int>(
          key: const Key('log_set_effort_choices'),
          showSelectedIcon: false,
          emptySelectionAllowed: true,
          segments: [
            for (final n in kRepsLeftChoices)
              ButtonSegment(
                value: n,
                label: Text(repsLeftChoiceLabel(n), key: Key('log_set_effort_$n')),
                tooltip: repsLeftLine(n),
              ),
          ],
          selected: left == null ? const <int>{} : {left},
          // Tapping the chosen answer again keeps it; Clear removes it.
          onSelectionChanged: (s) => onChanged(s.isEmpty ? left : s.single),
        ),
        const SizedBox(height: 6),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(line, key: const Key('log_set_effort_line'), style: tokens.bodySmall.copyWith(color: palette.fg2)),
              ),
            ),
            // Beside the line rather than the question, which keeps the
            // question on one line on a phone.
            if (left != null)
              TextButton(
                key: const Key('log_set_effort_clear'),
                style: TextButton.styleFrom(minimumSize: const Size(0, 32), padding: const EdgeInsets.symmetric(horizontal: 8)),
                onPressed: () => onChanged(null),
                child: const Text('Clear'),
              ),
          ],
        ),
      ],
    );
  }
}
