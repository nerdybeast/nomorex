import '../../../core/utils/exercise_name.dart';
import '../../../shared/models/one_rep_max.dart';
import '../models/workout_exercise.dart';
import '../models/workout_set.dart';

/// The exercise id whose 1RM a set's percentage should resolve against:
/// the set's own [WorkoutSet.basisExerciseId] if one was chosen, otherwise
/// the exercise the set belongs to (today's only behavior).
String resolveBasisExerciseId(WorkoutSet set, WorkoutExercise exercise) =>
    set.basisExerciseId ?? exercise.exerciseId;

/// The viewer's 1RM for a set's basis lift, or null if they have none.
///
/// Falls back from exercise id to exercise name because the id is only
/// meaningful within one user's catalog: on someone else's public workout the
/// set points at *their* exercise row, so a viewer who has recorded a PR for
/// the same lift — under their own id — would otherwise look like they had no
/// 1RM at all. Names are compared by [normalizeExerciseName], and an official
/// exercise's aliases count (see `oneRepMaxByNameProvider`).
OneRepMax? lookupOneRepMax({
  required String basisExerciseId,
  required String basisExerciseName,
  required Map<String, OneRepMax> byExerciseId,
  required Map<String, OneRepMax> byExerciseName,
}) {
  return byExerciseId[basisExerciseId] ??
      byExerciseName[normalizeExerciseName(basisExerciseName)];
}

/// Shown in place of a load for an open-load set.
const kOpenLoadLabel = 'choose load';

/// Whether a set prescribes no load (`weight_mode = 'open'`), leaving the
/// weight to the lifter.
bool isOpenLoad(String weightMode) => weightMode == 'open';

/// Whether a set has no load at all (`weight_mode = 'none'`): an Assault
/// Bike or a Plank. Unlike [isOpenLoad] there's nothing to pick, so it shows
/// no load line, never "choose load" and never the Set PR shortcut.
bool isNoLoad(String weightMode) => weightMode == 'none';

/// Resolves a set's working weight in kg.
///
/// - `absolute` mode returns [absoluteWeightKg] (the user typed a fixed load).
/// - `percentage` mode returns `percentage/100 * oneRepMaxKg`, or `null` when
///   the user has no recorded 1-rep max for the lift.
/// - `open` and `none` modes always return `null`: no load is prescribed.
///   Check [isOpenLoad] and [isNoLoad] first so that null isn't mistaken for
///   a missing 1RM (no "Add PR" shortcut, nothing to resolve).
double? resolveSetWeightKg({
  required String weightMode,
  double? percentage,
  double? absoluteWeightKg,
  double? oneRepMaxKg,
}) {
  if (weightMode == 'absolute') return absoluteWeightKg;
  if (weightMode == 'percentage') {
    if (oneRepMaxKg == null || percentage == null) return null;
    return percentage / 100 * oneRepMaxKg;
  }
  return null;
}

/// A set's working weight as a range in kg: [low] always, [high] only when a
/// percentage set prescribes a %1RM range ("67–72.5%"). Both ends resolve
/// from the same 1RM. Null exactly when [resolveSetWeightKg] is, i.e. a
/// percentage set with no 1RM to resolve against.
({double low, double? high})? resolveSetWeightRangeKg({
  required String weightMode,
  double? percentage,
  double? percentageMax,
  double? absoluteWeightKg,
  double? oneRepMaxKg,
}) {
  final low = resolveSetWeightKg(
    weightMode: weightMode,
    percentage: percentage,
    absoluteWeightKg: absoluteWeightKg,
    oneRepMaxKg: oneRepMaxKg,
  );
  if (low == null) return null;
  final isRange = weightMode == 'percentage' &&
      percentageMax != null &&
      percentageMax != percentage &&
      oneRepMaxKg != null;
  return (low: low, high: isRange ? percentageMax / 100 * oneRepMaxKg : null);
}
