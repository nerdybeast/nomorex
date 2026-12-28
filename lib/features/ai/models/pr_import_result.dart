import '../../../core/utils/one_rep_max_formula.dart';
import '../../../core/utils/weight_converter.dart';
import '../../../shared/models/one_rep_max.dart';
import '../../exercises/models/exercise.dart';
import '../../exercises/utils/exercise_match.dart';
import '../../../core/utils/exercise_name.dart';
import '../../personal_bests/models/personal_best.dart';
import '../../personal_bests/utils/current_max.dart';
import '../../personal_bests/utils/pr_records.dart';
import 'ai_import_result.dart';

/// The result of a PR import (#251), as `packages/import_pipeline`'s
/// `normalize_prs.dart` and the hosted function's `prs.ts` store it.
class PrImportResult {
  const PrImportResult({required this.prs, this.notImported = const [], this.handwritten = false});

  factory PrImportResult.fromJson(Map<String, dynamic> json) => PrImportResult(
    prs: [
      for (final p in (json['prs'] as List?) ?? const [])
        if (p is Map) ?ImportedPr.fromJson(Map<String, dynamic>.from(p)),
    ],
    notImported: [
      for (final n in (json['notImported'] as List?) ?? const [])
        if (n is Map && n['text'] is String) (text: n['text'] as String, reason: notImportedReason(n['reason'])),
    ],
    handwritten: (json['flags'] as Map?)?['handwritten'] == true,
  );

  final List<ImportedPr> prs;

  /// What was in the files but isn't a lifted weight, and why.
  final List<({String text, String reason})> notImported;
  final bool handwritten;
}

String notImportedReason(Object? reason) => switch (reason) {
  'estimated' => 'An estimate',
  'goal' => 'A goal',
  'percentage' => 'A percentage',
  'no_weight' => 'No weight',
  'unreadable' => "Couldn't be read",
  _ => 'Not a PR',
};

/// One PR as it was read. The review's changes are kept apart, in [PrEdit].
class ImportedPr {
  const ImportedPr({
    required this.name,
    required this.weight,
    this.match,
    this.unit,
    this.reps = 1,
    this.date,
    this.dateText,
    this.dateApproximate = false,
    this.dateOptions,
    this.note,
    this.text,
  });

  static ImportedPr? fromJson(Map<String, dynamic> json) {
    final name = json['name'];
    final weight = json['weight'];
    if (name is! String || weight is! num) return null;
    final options = json['dateOptions'];
    final mdy = options is Map ? _day(options['mdy']) : null;
    final dmy = options is Map ? _day(options['dmy']) : null;
    return ImportedPr(
      name: name,
      match: ImportMatch.fromJson(json['match']),
      weight: weight.toDouble(),
      unit: json['unit'] as String?,
      reps: (json['reps'] as num?)?.toInt() ?? 1,
      date: _day(json['date']),
      dateText: json['dateText'] as String?,
      dateApproximate: json['dateApproximate'] == true,
      dateOptions: mdy == null || dmy == null ? null : (mdy: mdy, dmy: dmy),
      note: json['note'] as String?,
      text: json['text'] as String?,
    );
  }

  static DateTime? _day(Object? v) => v is String ? DateTime.tryParse(v) : null;

  /// The lift as printed, and the exercise it was matched to.
  final String name;
  final ImportMatch? match;
  final double weight;

  /// `kg` or `lb`, or null when the file prints none.
  final String? unit;
  final int reps;
  final DateTime? date;

  /// The date as printed.
  final String? dateText;

  /// [date] was filled in from a month or a year.
  final bool dateApproximate;

  /// The two days a date like 3/4/24 could be, month first or day first.
  final ({DateTime mdy, DateTime dmy})? dateOptions;
  final String? note;
  final String? text;
}

/// What the lifter changed on one PR. Null fields stay as read.
class PrEdit {
  const PrEdit({this.exercise, this.weight, this.unit, this.reps, this.date});

  final ExerciseFix? exercise;
  final double? weight;

  /// `kg` or `lb`: a correction of what the number is in, not a conversion.
  final String? unit;
  final int? reps;
  final DateTime? date;
}

/// Where a PR's date stands.
enum PrDateState {
  known,

  /// 3/4/24, until the lifter says which way round the file writes dates.
  ambiguous,

  /// None in the file: saved as today unless the lifter sets one.
  missing,
}

/// One PR as it would be saved: what was read, the lifter's edits, and their
/// answers for the whole file.
class ReviewedPr {
  const ReviewedPr({
    required this.index,
    required this.source,
    required this.name,
    required this.exercise,
    required this.weightKg,
    required this.reps,
    required this.date,
    required this.dateState,
    required this.alreadySaved,
    required this.included,
  });

  final int index;
  final ImportedPr source;

  /// The exercise it's saved to: [exercise]'s name, or a new custom one's.
  final String name;

  /// Null when it isn't one of the lifter's exercises yet.
  final Exercise? exercise;

  /// Null until the lifter says what unit the file is in.
  final double? weightKg;
  final int reps;

  /// The day it's saved on. Null when [dateState] isn't [PrDateState.known].
  final DateTime? date;
  final PrDateState dateState;

  /// The lifter already has this PR.
  final bool alreadySaved;
  final bool included;

  /// Two PRs with the same key are the same lift.
  String get liftKey => exercise?.id ?? normalizeExerciseName(name);
}

DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// Every PR of [result] as it would be saved now.
///
/// [unit] and [monthFirst] are the answers for the weights with no unit and
/// the dates that read two ways; [undatedAs] is the date set for all the PRs
/// with none. [ticks] holds the rows ticked or unticked by hand: otherwise a
/// PR the lifter already has starts unticked. A date still to come can't be a
/// PR's, so it counts as missing.
List<ReviewedPr> reviewPrs(
  PrImportResult result, {
  required List<Exercise> catalog,
  required List<PersonalBest> saved,
  required DateTime today,
  Map<int, PrEdit> edits = const {},
  Map<int, bool> ticks = const {},
  String? unit,
  bool? monthFirst,
  DateTime? undatedAs,
}) {
  final byId = {for (final e in catalog) e.id: e};
  final day = _dateOnly(today);
  return [
    for (final (i, pr) in result.prs.indexed)
      () {
        final edit = edits[i];
        final (Exercise? exercise, String name) = switch (edit?.exercise) {
          UseExistingExercise(:final exercise) => (exercise, exercise.name),
          CreateCustomExercise(:final name) => switch (findExerciseByName(catalog, name)) {
            final e? => (e, e.name),
            null => (null, name.trim()),
          },
          null => switch (byId[pr.match?.exerciseId] ?? findExerciseByName(catalog, pr.name)) {
            final e? => (e, e.name),
            null => (null, pr.name),
          },
        };
        final weight = edit?.weight ?? pr.weight;
        final weightKg = switch (edit?.unit ?? pr.unit ?? unit) {
          null => null,
          'lb' => (lbsToKg(weight) * 1000).roundToDouble() / 1000,
          _ => weight,
        };
        final reps = edit?.reps ?? pr.reps;
        var date = edit?.date;
        var state = PrDateState.known;
        if (date == null) {
          final options = pr.dateOptions;
          date = pr.date ?? (options == null || monthFirst == null ? null : (monthFirst ? options.mdy : options.dmy));
          if (date == null && options != null) {
            state = PrDateState.ambiguous;
          } else if (date == null || date.isAfter(day)) {
            date = undatedAs;
            if (date == null) state = PrDateState.missing;
          }
        }
        final alreadySaved =
            exercise != null &&
            weightKg != null &&
            saved.any(
              (e) =>
                  e.exerciseId == exercise.id &&
                  e.isLifted &&
                  e.reps == reps &&
                  (e.weightKg - weightKg).abs() < kSameLiftToleranceKg &&
                  // With no date of its own it's taken for the one saved.
                  (state != PrDateState.known || _dateOnly(e.date) == _dateOnly(date!)),
            );
        return ReviewedPr(
          index: i,
          source: pr,
          name: name,
          exercise: exercise,
          weightKg: weightKg,
          reps: reps,
          date: date,
          dateState: state,
          alreadySaved: alreadySaved,
          included: ticks[i] ?? !alreadySaved,
        );
      }(),
  ];
}

/// A lift that already has a current max, and the imported PR that could
/// replace it.
class CurrentMaxChoice {
  const CurrentMaxChoice({required this.exercise, required this.current, required this.pr, required this.imported});

  final Exercise exercise;
  final OneRepMax current;
  final ReviewedPr pr;
  final OneRepMax imported;
}

/// The lifts among the ticked PRs whose current max stays put unless the
/// lifter picks the imported one: the newest PR of the lift that can be a
/// max, when it differs from the one they have. A lift without a current max
/// needs no question; the server starts it from its newest PR.
List<CurrentMaxChoice> currentMaxChoices(
  List<ReviewedPr> prs, {
  required List<PersonalBest> saved,
  required OneRepMaxFormula formula,
  required DateTime today,
}) {
  final newest = <String, ReviewedPr>{};
  for (final pr in prs) {
    final kg = pr.weightKg;
    if (!pr.included || pr.exercise == null || kg == null || oneRepMaxOf(kg, pr.reps, formula) == null) continue;
    final best = newest[pr.exercise!.id];
    if (best == null || _newer(pr, best, today)) newest[pr.exercise!.id] = pr;
  }
  return [
    for (final pr in newest.values)
      if ((
            liftMaxes([
              for (final e in saved)
                if (e.exerciseId == pr.exercise!.id) e,
            ], formula)?.max,
            oneRepMaxOf(pr.weightKg!, pr.reps, formula)!,
          )
          case (final current?, final imported)
          when (current.kg - imported.kg).abs() >= kSameLiftToleranceKg)
        CurrentMaxChoice(exercise: pr.exercise!, current: current, pr: pr, imported: imported),
  ];
}

/// Newest first, then heaviest, as `ai_import_create_prs` orders one day.
bool _newer(ReviewedPr a, ReviewedPr b, DateTime today) {
  final byDate = (a.date ?? _dateOnly(today)).compareTo(b.date ?? _dateOnly(today));
  if (byDate != 0) return byDate > 0;
  final byWeight = a.weightKg!.compareTo(b.weightKg!);
  return byWeight != 0 ? byWeight > 0 : a.reps > b.reps;
}

/// What `ai_import_accept` takes for the ticked PRs. [asCurrentMax] holds the
/// indexes of the PRs that replace a current max. One with no date is left
/// without, and the server saves it as today.
Map<String, dynamic> buildPrPayload(List<ReviewedPr> prs, {Set<int> asCurrentMax = const {}}) => {
  'type': 'prs',
  'prs': [
    for (final pr in prs)
      if (pr.included)
        {
          'name': pr.name,
          'match': pr.exercise == null
              ? null
              : {'exerciseId': pr.exercise!.id, 'name': pr.exercise!.name, 'confidence': 'exact'},
          'weightKg': pr.weightKg,
          'reps': pr.reps,
          if (pr.date case final d?)
            'date':
                '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-'
                '${d.day.toString().padLeft(2, '0')}',
          'note': ?pr.source.note,
          if (asCurrentMax.contains(pr.index)) 'useAsCurrentMax': true,
        },
  ],
};
