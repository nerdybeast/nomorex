import '../../../core/utils/exercise_name.dart';
import '../../../core/utils/one_rep_max_formula.dart';
import '../../personal_bests/models/personal_best.dart';
import '../../personal_bests/utils/current_max.dart';
import '../../personal_bests/utils/max_evidence.dart';
import '../models/program.dart';

/// A lift some of a program's percentage sets are figured from: the set's
/// basis exercise, or its own exercise when it has none. [id] is from the
/// program's owner's catalog, so on someone else's program only [name] means
/// anything to the viewer.
typedef BasisLift = ({String id, String name});

/// Every basis lift of [program]'s percentage sets, in the order they first
/// appear, across every week. Lifts used only by fixed, open or no-load sets
/// are left out: nothing about them depends on a max.
List<BasisLift> programBasisLifts(Program program) {
  final lifts = <String, BasisLift>{};
  for (final week in program.weeks) {
    for (final day in week.days) {
      for (final exercise in day.exercises) {
        for (final set in exercise.sets) {
          if (set.weightMode != 'percentage') continue;
          final id = set.basisExerciseId ?? exercise.exerciseId;
          final name = set.basisExerciseId != null
              ? (set.basisExerciseName ?? exercise.exerciseName)
              : exercise.exerciseName;
          lifts.putIfAbsent(id, () => (id: id, name: name));
        }
      }
    }
  }
  return lifts.values.toList();
}

/// One basis lift the check-in asks about: with no [maxes] it has no max
/// yet; with them, its current max is older than [kCurrentMaxStaleAfter].
class MaxCheckItem {
  const MaxCheckItem({required this.lift, this.maxes, this.suggestion, this.stale = false});

  final BasisLift lift;
  final LiftMaxes? maxes;

  bool get hasMax => maxes != null;

  /// What the lifter's logged sets say instead of [maxes] (#234). Asked
  /// about in place of "Still right?" when there is one.
  final MaxSuggestion? suggestion;

  /// Whether [maxes] is older than [kCurrentMaxStaleAfter].
  final bool stale;
}

/// What the check-in found for a program: the lifts to ask about, and the
/// names of the ones that are up to date, which it only mentions.
class MaxCheckIn {
  const MaxCheckIn({required this.items, required this.upToDate});

  final List<MaxCheckItem> items;
  final List<String> upToDate;

  bool get isEmpty => items.isEmpty;
}

/// Sorts [lifts] into the ones to ask about and the ones that are up to date,
/// from the lifter's own [entries].
///
/// A lift matches the lifter's entries by exercise id, then by name
/// ([normalizeExerciseName]), because a program copied from someone else
/// names exercises by the owner's ids. [hasMaxByName] is the last resort: a
/// lift the lifter has a max for under another name (an official exercise's
/// alias) counts as up to date, since its sets will resolve, even though
/// there's no entry here to date it by.
MaxCheckIn maxCheckIn({
  required List<BasisLift> lifts,
  required List<PersonalBest> entries,
  required OneRepMaxFormula formula,
  required DateTime now,
  bool Function(String name)? hasMaxByName,
  MaxSuggestion? Function(BasisLift lift, LiftMaxes maxes)? suggestionFor,
}) {
  final byId = <String, List<PersonalBest>>{};
  final byName = <String, List<PersonalBest>>{};
  for (final entry in entries) {
    byId.putIfAbsent(entry.exerciseId, () => []).add(entry);
    byName.putIfAbsent(normalizeExerciseName(entry.exerciseName), () => []).add(entry);
  }

  final items = <MaxCheckItem>[];
  final upToDate = <String>[];
  for (final lift in lifts) {
    final own = byId[lift.id] ?? byName[normalizeExerciseName(lift.name)] ?? const <PersonalBest>[];
    final maxes = liftMaxes(own, formula);
    if (maxes == null) {
      if (hasMaxByName?.call(lift.name) ?? false) {
        upToDate.add(lift.name);
      } else {
        items.add(MaxCheckItem(lift: lift));
      }
    } else if ((suggestionFor?.call(lift, maxes), isCurrentMaxStale(maxes.entry.currentMaxDate, now)) case (final suggestion, final stale)
        when suggestion != null || stale) {
      items.add(MaxCheckItem(lift: lift, maxes: maxes, suggestion: suggestion, stale: stale));
    } else {
      upToDate.add(lift.name);
    }
  }
  return MaxCheckIn(items: items, upToDate: upToDate);
}

/// "Not sure" starts the lifter from this share of their old current max.
const double kNotSureShare = 0.9;

/// The lifter's answer for one lift. [yes], [notSure] and [entered] each save
/// a current max when the program starts; [later] saves nothing.
sealed class MaxAnswer {
  const MaxAnswer();
}

/// The old current max still holds.
class MaxKeep extends MaxAnswer {
  const MaxKeep();
}

/// Start from [kNotSureShare] of the old current max.
class MaxNotSure extends MaxAnswer {
  const MaxNotSure();
}

/// A weight × reps the lifter entered.
class MaxEntered extends MaxAnswer {
  const MaxEntered({required this.weightKg, required this.reps});
  final double weightKg;
  final int reps;
}

/// No max for now: the lift's sets say "No 1RM yet".
class MaxLater extends MaxAnswer {
  const MaxLater();
}

/// A suggestion's Use: its max, rounded as shown, saved as taken from the
/// set behind it.
class MaxUseSuggested extends MaxAnswer {
  const MaxUseSuggested({required this.weightKg, required this.sourceSetId});
  final double weightKg;
  final String sourceSetId;
}

/// Whether what [answer] saves was lifted, so it can count as a PR. A share of
/// the old max wasn't, and keeping an estimate leaves it one.
MaxKind maxKindToSave(MaxCheckItem item, MaxAnswer answer) => switch (answer) {
      MaxNotSure() => MaxKind.fromWorkout,
      MaxKeep() when !(item.maxes?.entry.isLifted ?? true) => MaxKind.fromWorkout,
      _ => MaxKind.current,
    };

/// What [answer] saves for [item], as weight × reps, or null when it saves
/// nothing.
({double weightKg, int reps})? maxToSave(MaxCheckItem item, MaxAnswer answer) => switch (answer) {
      // Keeping over a suggestion saves nothing new unless the max was stale
      // too, when keeping it is also saying it's still right.
      MaxKeep() => item.maxes == null || (item.suggestion != null && !item.stale)
          ? null
          : (weightKg: item.maxes!.entry.weightKg, reps: item.maxes!.entry.reps),
      MaxUseSuggested(:final weightKg) => (weightKg: weightKg, reps: 1),
      MaxNotSure() => item.maxes == null ? null : (weightKg: item.maxes!.max.kg * kNotSureShare, reps: 1),
      MaxEntered(:final weightKg, :final reps) => (weightKg: weightKg, reps: reps),
      MaxLater() => null,
    };
