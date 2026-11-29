import 'package:flutter/foundation.dart';
import 'package:genkit/genkit.dart';
import 'package:schemantic/schemantic.dart';

import '../../../core/utils/exercise_name.dart';
import '../../exercises/models/exercise.dart';
import '../../exercises/utils/exercise_match.dart';
import '../../programs/models/program_exercise.dart';
import '../../programs/utils/program_edit_summary.dart';
import '../../workouts/models/workout.dart';
import '../core/ai_generate.dart';
import '../core/ai_task.dart';
import '../core/token_budget.dart';
import 'suggest_text.dart';

/// What the exercise picker suggests from (Stage 10, #192): the workout or day
/// being edited, as an outline of the exercises already in it.
@immutable
class ExerciseSuggestSource {
  const ExerciseSuggestSource({required this.noun, required this.outline});

  /// What's being edited, lower case: "workout", "day".
  final String noun;

  /// One line per exercise already in it. Empty means nothing to go on, and
  /// the picker suggests nothing.
  final String outline;
}

/// The most suggestions shown.
const kMaxExerciseSuggestions = 3;

/// The longest outline and catalog list sent. Together with the instructions
/// they stay well inside an on-device context window (about 4,000 tokens on
/// Gemini Nano and Apple's base model).
const kSuggestExercisesOutlineMaxChars = 1500;
const kSuggestExercisesCatalogMaxChars = 2400;

/// The longest reason kept under a suggestion.
const kExerciseSuggestionReasonMaxLength = 60;

/// One suggested exercise: always a real row from the lifter's catalog.
@immutable
class ExerciseSuggestion {
  const ExerciseSuggestion(this.exercise, {this.reason});

  final Exercise exercise;

  /// Why it fits, in a few words ("Pairs with your clean pulls"), if the model
  /// gave one.
  final String? reason;
}

/// [exercises] as the model reads them: one line each, until
/// [kSuggestExercisesOutlineMaxChars].
String programExercisesOutline(Iterable<ProgramExercise> exercises, String unit) =>
    capLines([for (final e in exercises) '${e.exerciseName}: ${exerciseLine(e, unit)}'], kSuggestExercisesOutlineMaxChars);

/// [workout]'s exercises as the model reads them, as for a title suggestion,
/// until [kSuggestExercisesOutlineMaxChars].
String workoutExercisesOutline(Workout workout, String unit) =>
    capLines(workoutOutline(workout, unit).split('\n').where((l) => l.isNotEmpty), kSuggestExercisesOutlineMaxChars);

/// [lines] joined, stopping before the one that would go past [maxChars].
String capLines(Iterable<String> lines, int maxChars) {
  final out = StringBuffer();
  for (final line in lines) {
    if (out.length + line.length + 1 > maxChars) break;
    if (out.isNotEmpty) out.write('\n');
    out.write(line);
  }
  return out.toString();
}

/// The catalog names the model may choose from: active exercises only (the
/// picker's own filter), one per name, leaving out [excludeIds] and anything
/// already in the outline. Official exercises come first, then the lifter's
/// own, each A–Z, until [kSuggestExercisesCatalogMaxChars].
List<String> exerciseShortlist(Iterable<Exercise> catalog, {Set<String> excludeIds = const {}}) {
  final seen = <String>{};
  final active = [
    for (final e in catalog)
      if (!e.isRetired && !excludeIds.contains(e.id)) e,
  ]..sort((a, b) {
      if (a.isPredefined != b.isPredefined) return a.isPredefined ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
  final names = <String>[];
  var length = 0;
  for (final e in active) {
    if (!seen.add(normalizeExerciseName(e.name))) continue;
    if (length + e.name.length + 1 > kSuggestExercisesCatalogMaxChars) break;
    names.add(e.name);
    length += e.name.length + 1;
  }
  return names;
}

const _system =
    'You suggest exercises to add to a strength-training workout in a lifting log. '
    'Choose only from the catalog list you are given, and copy each name exactly as listed. '
    'Never repeat an exercise the workout already has, and never invent one. '
    'Each reason is a few plain words: no quotes, emoji or marketing.';

final _schema = SchemanticType.from<Map<String, dynamic>>(
  jsonSchema: {
    'type': 'object',
    'properties': {
      'suggestions': {
        'type': 'array',
        'items': {
          'type': 'object',
          'properties': {
            'name': {'type': 'string'},
            'reason': {'type': 'string'},
          },
          'required': ['name', 'reason'],
        },
      },
    },
    'required': ['suggestions'],
  },
  parse: (json) => Map<String, dynamic>.from(json as Map),
);

/// Asks the on-device model on [route] for up to [kMaxExerciseSuggestions]
/// exercises that fit [source], chosen from [catalog]. Every name the model
/// returns is looked up with [findExerciseByName]; one that isn't a catalog
/// row, is retired, or is already in the workout ([excludeIds]) is dropped,
/// so nothing invented ever reaches the picker and nothing is created.
/// Failures come out as `AiProviderException`, like every model call.
///
/// With [counter], the prompt is trimmed until it fits the model's context
/// window (#204): see [exerciseLinePriority] for what goes first.
Future<List<ExerciseSuggestion>> suggestExercises(
  Genkit ai,
  AiRoute route, {
  required ExerciseSuggestSource source,
  required List<Exercise> catalog,
  Set<String> excludeIds = const {},
  OnDeviceTokenCounter? counter,
}) async {
  final shortlist = exerciseShortlist(catalog, excludeIds: excludeIds);
  final outline = [for (final l in source.outline.split('\n')) if (l.trim().isNotEmpty) l];
  if (outline.isEmpty || shortlist.isEmpty) return const [];
  final noun = source.noun;
  final priority = exerciseLinePriority(outline.length, shortlist.length);
  const maxOutputTokens = 200;
  final prompt = await fitPrompt(
    counter: counter,
    system: _system,
    schema: _schema.jsonSchema(),
    maxOutputTokens: maxOutputTokens,
    lines: priority.length,
    build: (keep) {
      final kept = priority.take(keep).toSet();
      return 'Suggest up to $kMaxExerciseSuggestions exercises from the catalog that would round out this $noun, '
          'each with a reason of at most 8 words.\n\n'
          '${noun[0].toUpperCase()}${noun.substring(1)}:\n'
          '${[for (var i = 0; i < outline.length; i++) if (kept.contains((outline: true, index: i))) outline[i]].join('\n')}\n\n'
          'Catalog:\n'
          '${[for (var i = 0; i < shortlist.length; i++) if (kept.contains((outline: false, index: i))) shortlist[i]].join('\n')}';
    },
  );
  final reply = await generateWithRoute(
    ai,
    route,
    system: _system,
    prompt: prompt,
    outputSchema: _schema,
    config: {'maxOutputTokens': maxOutputTokens, 'temperature': 0.5},
    timeout: const Duration(seconds: 45),
  );
  return matchExerciseSuggestions(reply.output?['suggestions'], catalog, excludeIds: excludeIds);
}

/// The order an exercise prompt's lines survive trimming, most important
/// first: the workout's first exercise, the first [kCatalogFloor] catalog
/// names, the rest of the workout, then the rest of the catalog. So the
/// catalog's tail goes first, then the workout's, and a prompt is never left
/// with nothing to choose from or nothing to go on.
List<({bool outline, int index})> exerciseLinePriority(int outlineLines, int catalogLines) {
  final floor = catalogLines < kCatalogFloor ? catalogLines : kCatalogFloor;
  return [
    if (outlineLines > 0) (outline: true, index: 0),
    for (var i = 0; i < floor; i++) (outline: false, index: i),
    for (var i = 1; i < outlineLines; i++) (outline: true, index: i),
    for (var i = floor; i < catalogLines; i++) (outline: false, index: i),
  ];
}

/// Catalog names kept ahead of the workout's later exercises when trimming.
const kCatalogFloor = 20;

/// The model's `suggestions` as catalog rows: unmatched, retired, excluded and
/// repeated names dropped, at most [kMaxExerciseSuggestions].
List<ExerciseSuggestion> matchExerciseSuggestions(
  Object? suggestions,
  List<Exercise> catalog, {
  Set<String> excludeIds = const {},
}) {
  if (suggestions is! List) return const [];
  final out = <ExerciseSuggestion>[];
  final taken = <String>{...excludeIds};
  for (final s in suggestions) {
    if (s is! Map) continue;
    final name = s['name'];
    if (name is! String) continue;
    final exercise = findExerciseByName(catalog, name);
    if (exercise == null || exercise.isRetired || !taken.add(exercise.id)) continue;
    final reason = s['reason'];
    out.add(ExerciseSuggestion(
      exercise,
      reason: reason is String ? cleanModelText(reason, kExerciseSuggestionReasonMaxLength, dropFullStop: true) : null,
    ));
    if (out.length == kMaxExerciseSuggestions) break;
  }
  return out;
}
