import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../exercises/providers/exercises_provider.dart';
import '../core/ai_provider_exception.dart';
import '../core/ai_task.dart';
import '../core/genkit_provider.dart';
import '../core/model_router_provider.dart';
import '../utils/suggest_exercises.dart';

part 'exercise_suggestions_provider.g.dart';

/// What the picker shows above its lists: the suggestions, or why there are
/// none. A failure is a value rather than an error so Riverpod doesn't
/// re-run the model on its own; Retry invalidates the provider.
typedef ExerciseSuggestionsResult = ({List<ExerciseSuggestion> suggestions, String? failure});

/// On-device exercise suggestions for the picker (Stage 10, #192), run once
/// per picker: the picker watches this for as long as it's open, so typing a
/// search and clearing it doesn't ask again. Empty when no on-device model
/// can run the task.
///
/// [excludedIds] is the exercise ids already in the workout or day, joined
/// with commas, so the family key compares by value.
@riverpod
Future<ExerciseSuggestionsResult> exerciseSuggestions(
  Ref ref, {
  required String noun,
  required String outline,
  required String excludedIds,
}) async {
  const none = (suggestions: <ExerciseSuggestion>[], failure: null);
  final route = ref.watch(modelForTaskProvider(AiTask.suggestExercises));
  if (route == null || outline.trim().isEmpty) return none;
  try {
    final catalog = await ref.read(exercisesProvider.future);
    final ai = await ref.read(genkitProvider.future);
    final suggestions = await suggestExercises(
      ai,
      route,
      source: ExerciseSuggestSource(noun: noun, outline: outline),
      catalog: catalog,
      excludeIds: {for (final id in excludedIds.split(',')) if (id.isNotEmpty) id},
      counter: ref.read(onDeviceTokenCounterProvider),
    );
    return (suggestions: suggestions, failure: null);
  } on AiProviderException catch (e) {
    return (suggestions: const <ExerciseSuggestion>[], failure: e.message);
  }
}
