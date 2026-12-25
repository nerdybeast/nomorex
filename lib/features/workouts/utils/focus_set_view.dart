import '../../../core/utils/distance_converter.dart';
import '../../../core/utils/percent_range.dart';
import '../../../core/utils/rpe.dart';
import '../../../core/utils/weight_converter.dart';
import '../../../shared/models/one_rep_max.dart';
import '../../programs/utils/program_day_brief.dart' show repsNumber;
import 'focus_sequence.dart';
import 'set_resolver.dart';
import 'set_result.dart';
import 'set_target.dart';

/// How a load is colored: `info` blue when it's resolved from a 1RM, `fg-1`
/// when it's fixed, logged or carried over, `fg-3` when there's none yet.
enum FocusLoadTone { resolved, plain, missing }

/// One set as focus mode writes it, on its own and in the Next card. A set
/// already logged reads back what was logged.
class FocusSetView {
  const FocusSetView._({
    required this.target,
    required this.load,
    required this.otherUnitLoad,
    required this.tone,
    required this.weightKg,
    required this.prescribedKg,
    required this.lastUsedKg,
    required this.details,
    required this.missingOneRepMax,
  });

  factory FocusSetView.of(
    FocusSet f, {
    required Map<String, OneRepMax> byExerciseId,
    required Map<String, OneRepMax> byExerciseName,
    required String unit,
    required DistanceUnit distanceUnit,
  }) {
    final set = f.set;
    final isPct = set.weightMode == 'percentage';
    final max = lookupOneRepMax(
      basisExerciseId: resolveBasisExerciseId(set, f.exercise),
      basisExerciseName: set.basisExerciseName ?? f.exercise.exerciseName,
      byExerciseId: byExerciseId,
      byExerciseName: byExerciseName,
    );
    final range = resolveSetWeightRangeKg(
      weightMode: set.weightMode,
      percentage: set.percentage,
      percentageMax: set.percentageMax,
      absoluteWeightKg: set.absoluteWeightKg,
      oneRepMaxKg: max?.kg,
    );
    final prescribedKg = prescribedWeightKg(set, max);
    final lastUsedKg = lastUsedWeightKg(set, f.exercise, prescribedKg);
    final result = setResultOf(set, prescribedKg);
    final logged = set.isDone;

    // The load on screen: the logged one, else the prescription (as a range
    // when it is one), else what the exercise was last done with.
    final double? weightKg = isNoLoad(set.weightMode) || set.isSkipped
        ? prescribedKg
        : (logged ? result.weightKg : prescribedKg ?? lastUsedKg);
    final asPrescribed = prescribedKg != null && !(logged && result.weightChanged);
    final estimated = isPct && asPrescribed && (max?.isEstimated ?? false);

    String? load;
    String? other;
    var tone = FocusLoadTone.plain;
    if (weightKg != null) {
      // "108 lbs / 49 kg" is split so the leading unit can be set large.
      final parts = formatWeightRangeForPreference(weightKg, asPrescribed ? range?.high : null, unit).split(' / ');
      load = parts.first;
      if (parts.length > 1) other = estimated ? '${parts.last} (est.)' : parts.last;
      if (isPct && asPrescribed) tone = FocusLoadTone.resolved;
    } else if (isPct) {
      load = formatPercentTarget(set.percentage, set.percentageMax);
    } else if (!isNoLoad(set.weightMode)) {
      load = logged || set.isSkipped ? null : kOpenLoadLabel;
      tone = FocusLoadTone.missing;
    }

    final String amount;
    if (set.measure.isReps) {
      amount = logged ? '${result.reps ?? '?'}' : repsNumber(set.targetReps, set.targetRepsMax);
    } else if (logged && result.amount != null) {
      amount = formatMeasureValue(set.measure, result.amount!, distanceUnit);
    } else {
      amount = setTarget(
        measure: set.measure,
        targetAmount: set.targetAmount,
        targetAmountMax: set.targetAmountMax,
        distanceUnit: distanceUnit,
      );
    }
    final target = load != null
        ? '$amount ${set.measure.isReps ? '×' : '@'}'
        : (set.measure.isReps ? '$amount ${amount == '1' ? 'rep' : 'reps'}' : amount);

    final List<String> details;
    if (set.isSkipped) {
      details = ['Skipped'];
    } else if (logged) {
      final reps = result.reps;
      details = [
        'Logged',
        if (set.measure.isReps && result.repsDiffer(set) && reps != null)
          '$reps of ${repsNumber(set.targetReps, set.targetRepsMax)} reps'
        else if (!result.weightChanged && !result.amountDiffers(set) && (result.prescribedKg != null || isNoLoad(set.weightMode)))
          'as prescribed',
        for (final (m, v) in recordedExtras(set)) formatMeasureValue(m, v, distanceUnit),
        if (result.rpe case final rpe?) 'RPE ${formatRpe(rpe)}',
      ];
    } else {
      final basis = set.basisExerciseId != null ? set.basisExerciseName ?? f.exercise.exerciseName : '1RM';
      details = [
        ?set.scoreMeasure?.scoreLabel,
        if (isPct && (max != null || lastUsedKg != null))
          '${formatPercentTarget(set.percentage, set.percentageMax)} of $basis'
              // With one unit there's no second line to carry the marker.
              '${estimated && other == null ? ' (est.)' : ''}',
        ?formatRpeTarget(set.rpeMin, set.rpeMax),
        if (lastUsedKg != null) 'Same as your last set',
      ];
    }

    return FocusSetView._(
      target: target,
      load: load,
      otherUnitLoad: other,
      tone: tone,
      weightKg: weightKg,
      prescribedKg: prescribedKg,
      lastUsedKg: lastUsedKg,
      details: details,
      missingOneRepMax: isPct && max == null && !f.isHandled,
    );
  }

  /// "3 ×", "40 m @", or the whole prescription of a set with no load
  /// ("0:45", "15 cal").
  final String target;

  /// "108 lbs", "75%" with no 1RM, "choose load", or null for no load.
  final String? load;

  /// The same load in kg when both units are shown.
  final String? otherUnitLoad;
  final FocusLoadTone tone;

  /// The kg behind [load]; null when it isn't a weight.
  final double? weightKg;
  final double? prescribedKg;
  final double? lastUsedKg;

  /// "70% of 1RM", "RPE 8"; or how a logged set went.
  final List<String> details;

  /// A percentage set with nothing to resolve against.
  final bool missingOneRepMax;
}
